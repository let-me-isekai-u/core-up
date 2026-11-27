using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Administration;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace CoreUp.Infrastructure.Premium;

public sealed class SurveyReadinessService(CoreUpDbContext db, AccountAccessService access,
    TrainingRecommendationService training, TimeProvider clock)
{
    private static readonly SurveySectionReadiness NotApplicable = Section("NotApplicable", "None");
    private static readonly SurveySectionReadiness Skipped = Section("OptionalSkipped", "None");

    public async Task<SurveyReadinessResponse> GetAsync(Guid userId, string? timeZoneId, CancellationToken ct)
    {
        var entitlement = await access.CurrentAsync(userId, ct);
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        var assessment = profile is null ? null : FitnessAssessmentScoring.FromProfile(profile);
        var standardReady = assessment?.AllowedLevels.Contains(profile!.FitnessLevel) == true;
        var assessmentState = standardReady ? Section("Ready", "None") :
            Section("Incomplete", "CompleteAssessment", ["confirmedAssessment"]);
        var measurements = new SurveyMeasurements(profile?.DateOfBirth, profile?.HeightCm, profile?.WeightKg);
        var trainingState = NotApplicable;
        var nutritionState = NotApplicable;
        var drafts = await db.SurveyDrafts.AsNoTracking().Where(x => x.UserId == userId &&
            (entitlement.HasPremium || x.Section == SurveySection.Assessment)).ToListAsync(ct);
        var assessmentDraft = Read<AssessmentSurveyInputs>(drafts.SingleOrDefault(x => x.Section == SurveySection.Assessment));
        SurveyStep<TrainingSurveyInputs>? trainingDraft = null;
        SurveyStep<NutritionSurveyInputs>? nutritionDraft = null;
        NutritionGuidanceResponse? guidance = null;
        bool scheduleNeedsReview = false, measurementsNeedConfirmation = false;
        if (entitlement.HasPremium)
        {
            var now = clock.GetUtcNow().UtcDateTime;
            var zone = timeZoneId is null ? null : CoreLocalCalendar.Zone(timeZoneId);
            trainingDraft = Read<TrainingSurveyInputs>(drafts.SingleOrDefault(x => x.Section == SurveySection.Training));
            nutritionDraft = Read<NutritionSurveyInputs>(drafts.SingleOrDefault(x => x.Section == SurveySection.Nutrition));
            trainingState = await InspectTraining(userId, trainingDraft, zone, now, ct);
            measurementsNeedConfirmation = MeasurementsNeedConfirmation(nutritionDraft, profile);
            (nutritionState, guidance) = InspectNutrition(nutritionDraft, profile, zone, now, measurementsNeedConfirmation);
            scheduleNeedsReview = await ScheduledPlanNeedsReviewAsync(userId, now, ct);
        }
        var overall = assessmentState.Status == "Incomplete" ? assessmentState :
            entitlement.HasPremium ? trainingState : assessmentState;
        var missingSections = new List<string>();
        if (assessmentState.Status == "Incomplete") missingSections.Add("assessment");
        if (trainingState.Status == "Incomplete") missingSections.Add("training");
        if (nutritionState.Status == "Incomplete") missingSections.Add("nutrition");
        return new(entitlement.HasPremium ? "Premium" : "Free", overall.Status, overall.Status == "Incomplete",
            overall.NextAction, standardReady, trainingState.Status == "Ready", nutritionState.Status == "Ready",
            guidance?.ReeEstimateKcalPerDay is not null, trainingState.NeedsConsent || nutritionState.NeedsConsent,
            scheduleNeedsReview, missingSections,
            assessmentState.MissingFields.Concat(trainingState.MissingFields).Concat(nutritionState.MissingFields).Distinct().ToArray(),
            assessmentState, trainingState, nutritionState, guidance?.FoodBasketStatus,
            measurementsNeedConfirmation ? ["confirmCurrentMeasurements"] :
                guidance?.MissingInputs.Where(x => x is "currentHeightCm" or "currentWeightKg" or "equationBranch").ToArray() ?? [],
            measurements, assessmentDraft, trainingDraft, nutritionDraft);
    }

    private async Task<bool> ScheduledPlanNeedsReviewAsync(Guid userId, DateTime now, CancellationToken ct)
    {
        var cutoff = DateOnly.FromDateTime(now.AddDays(-1));
        var days = await db.CoreCalendarDays.AsNoTracking().Where(x => x.UserId == userId && x.IsCurrent &&
            x.Kind == CoreDayKind.Workout && x.LocalDate >= cutoff).Select(x => new { x.LocalDate, x.TimeZoneId, x.WorkoutPlanId }).ToListAsync(ct);
        var planIds = days.Where(x => x.LocalDate >= CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(x.TimeZoneId)))
            .Select(x => x.WorkoutPlanId).Distinct().ToArray();
        if (planIds.Length == 0) return false;
        var revision = await db.PremiumEntitlements.Where(x => x.UserId == userId).Select(x => x.Revision).SingleAsync(ct);
        foreach (var planId in planIds)
            if (!await ScheduledTrainingFreshness.IsCurrentAsync(db, userId, planId, revision, now, ct)) return true;
        return false;
    }

    private async Task<SurveySectionReadiness> InspectTraining(Guid userId, SurveyStep<TrainingSurveyInputs>? draft,
        TimeZoneInfo? zone, DateTime now, CancellationToken ct)
    {
        if (draft?.Consent == SurveyConsent.Declined) return Skipped;
        var granted = draft?.Consent == SurveyConsent.Granted && draft.ConsentVersion == TrainingRecommendationService.ConsentVersion;
        var inputs = draft?.Inputs;
        TrainingProposalResponse result;
        try
        {
            result = await training.InspectAsync(userId, new()
            {
                ConsentVersion = granted ? TrainingRecommendationService.ConsentVersion : "",
                PreferredMinutes = inputs?.PreferredMinutes ?? 0,
                AvailableWeekdays = inputs?.AvailableWeekdays,
                Goal = inputs?.Goal,
                TimeZoneId = zone?.Id ?? ""
            }, now, ct);
        }
        catch (AppException e) when (e.StatusCode is 400 or 422)
        {
            return Section("NeedsReview", "ReviewTraining", warnings: [e.Message]);
        }
        return result.Status switch
        {
            "Ready" => Section("Ready", "CreateRecommendation", warnings: result.Warnings),
            "NeedsReview" => Section("NeedsReview", "ReviewTraining", warnings: result.Warnings),
            _ => Section("Incomplete", result.MissingInputs.Any(x => x is "recentRecoveryCheckIn" or "recovery" or "painOrLimitation")
                ? "CompleteRecoveryCheckIn" : "CompleteTrainingSurvey", result.MissingInputs, !granted)
        };
    }

    private static (SurveySectionReadiness, NutritionGuidanceResponse?) InspectNutrition(SurveyStep<NutritionSurveyInputs>? draft,
        UserProfile? profile, TimeZoneInfo? zone, DateTime now, bool measurementsNeedConfirmation)
    {
        if (draft?.Consent == SurveyConsent.Declined) return (Skipped, null);
        if (draft?.Consent != SurveyConsent.Granted || draft.ConsentVersion != NutritionGuidanceService.ConsentVersion)
            return (Section("Incomplete", "CompleteNutritionSurvey", ["nutritionConsent"], true), null);
        if (zone is null) return (Section("Incomplete", "ProvideTimeZone", ["timeZoneId"]), null);
        var inputs = draft.Inputs;
        if (inputs.Screening is null) return (Section("Incomplete", "CompleteNutritionSurvey", ["screening"]), null);
        var guidance = NutritionGuidanceService.Evaluate(NutritionRequest(inputs, zone.Id, draft.ConsentVersion, measurementsNeedConfirmation),
            profile, CoreLocalCalendar.LocalDate(now, zone));
        var section = guidance.Status switch
        {
            "NeedsReviewedPolicy" => Section("Ready", "ViewNutritionGuidance"),
            "NeedsProfessionalReview" => Section("NeedsReview", "ReviewNutritionScreening", guidance.MissingInputs, warnings: guidance.Limits),
            _ => Section("Incomplete", "CompleteNutritionSurvey", guidance.MissingInputs)
        };
        return (section, guidance);
    }

    public Task<SurveyStep<TrainingSurveyInputs>> SaveTrainingAsync(Guid userId, SaveSurveyStep<TrainingSurveyInputs> request, CancellationToken ct)
    {
        if (request.ConfirmCurrentMeasurements)
            throw new AppException(400, "Xác nhận số đo chỉ áp dụng cho khảo sát dinh dưỡng.");
        if (request.Inputs.Goal is FitnessGoal goal && !Enum.IsDefined(goal))
            throw new AppException(400, "Mục tiêu tập luyện không hợp lệ.");
        if (request.Inputs.AvailableWeekdays is { } days) CoreLocalCalendar.Mask(days);
        return SaveAsync(userId, SurveySection.Training, request, TrainingRecommendationService.ConsentVersion, ct);
    }

    public Task<SurveyStep<AssessmentSurveyInputs>> SaveAssessmentAsync(Guid userId, SaveSurveyStep<AssessmentSurveyInputs> request,
        CancellationToken ct)
    {
        if (request.Consent is not null || request.ConsentVersion is not null || request.ConfirmCurrentMeasurements ||
            request.Inputs.QuestionnaireVersion != FitnessAssessmentScoring.Version ||
            request.Inputs.Answers?.Any(x => x is < 0 or > 2) == true ||
            (request.Inputs.UserSelectedLevel is FitnessLevel level && !Enum.IsDefined(level)))
            throw new AppException(400, "Bản nháp questionnaire không hợp lệ.");
        return SaveAsync(userId, SurveySection.Assessment, request, null, ct);
    }

    public Task<SurveyStep<NutritionSurveyInputs>> SaveNutritionAsync(Guid userId, SaveSurveyStep<NutritionSurveyInputs> request, CancellationToken ct)
    {
        if (request.ConfirmCurrentMeasurements && (request.Consent != SurveyConsent.Granted ||
            request.Inputs.HeightCm is null || request.Inputs.WeightKg is null))
            throw new AppException(400, "Cần đồng ý và xác nhận cả chiều cao lẫn cân nặng hiện tại.");
        if (request.Consent != SurveyConsent.Granted && JsonSerializer.Serialize(request.Inputs) != JsonSerializer.Serialize(new NutritionSurveyInputs()))
            throw new AppException(400, "Chỉ gửi dữ liệu dinh dưỡng khi đã đồng ý sử dụng dữ liệu.");
        NutritionGuidanceService.Validate(NutritionRequest(request.Inputs, "UTC", request.ConsentVersion));
        return SaveAsync(userId, SurveySection.Nutrition, request, NutritionGuidanceService.ConsentVersion, ct);
    }

    private async Task<SurveyStep<T>> SaveAsync<T>(Guid userId, SurveySection section, SaveSurveyStep<T> request,
        string? currentConsentVersion, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        if (section != SurveySection.Assessment) await PremiumAccess.RequireAsync(db, userId, now, ct);
        if (request.Inputs is null || !Validator.TryValidateObject(request.Inputs, new(request.Inputs), null, true) ||
            request.Consent is not (null or SurveyConsent.Granted or SurveyConsent.Declined) ||
            (request.Consent == SurveyConsent.Granted ? request.ConsentVersion != currentConsentVersion : request.ConsentVersion is not null))
            throw new AppException(400, "Dữ liệu hoặc phiên bản đồng ý khảo sát không hợp lệ.");
        var json = JsonSerializer.Serialize(request.Inputs);
        var row = await db.SurveyDrafts.SingleOrDefaultAsync(x => x.UserId == userId && x.Section == section, ct);
        if (row is not null && row.Consent == request.Consent && row.ConsentVersion == request.ConsentVersion &&
            JsonSerializer.Serialize(Read<T>(row)!.Inputs) == json)
        {
            var shouldConfirm = request.ConfirmCurrentMeasurements && request.Revision == row.Revision &&
                MeasurementsNeedConfirmation(Read<NutritionSurveyInputs>(row),
                    await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct));
            if (!shouldConfirm) return Read<T>(row)!;
        }
        if (request.Revision != row?.Revision) throw Conflict();
        if (row is null)
        {
            row = new() { UserId = userId, Section = section };
            db.SurveyDrafts.Add(row);
        }
        row.Consent = request.Consent;
        row.ConsentVersion = request.ConsentVersion;
        row.Inputs = json;
        row.Revision = Guid.NewGuid();
        row.UpdatedAtUtc = now;
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { throw Conflict(); }
        catch (DbUpdateException e) when (e.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        { throw Conflict(); }
        return Read<T>(row)!;
    }

    private static SurveyStep<T>? Read<T>(SurveyDraft? row) => row is null ? null :
        new(row.Revision, row.Consent, row.ConsentVersion, row.UpdatedAtUtc, JsonSerializer.Deserialize<T>(row.Inputs)!);

    private static bool MeasurementsNeedConfirmation(SurveyStep<NutritionSurveyInputs>? draft, UserProfile? profile) =>
        draft is not null && profile?.UpdatedAt > draft.UpdatedAtUtc &&
        ((draft.Inputs.HeightCm is not null && draft.Inputs.HeightCm != profile.HeightCm) ||
         (draft.Inputs.WeightKg is not null && draft.Inputs.WeightKg != profile.WeightKg));

    private static NutritionGuidanceRequest NutritionRequest(NutritionSurveyInputs inputs, string zone, string? consent,
        bool omitStaleMeasurements = false) => new()
    {
        TimeZoneId = zone, ConsentVersion = consent, Screening = inputs.Screening, EquationBranch = inputs.EquationBranch,
        ActivityBeyondCore = inputs.ActivityBeyondCore, Preference = inputs.Preference, Goal = inputs.Goal, AgeYears = inputs.AgeYears,
        HeightCm = omitStaleMeasurements ? null : inputs.HeightCm, WeightKg = omitStaleMeasurements ? null : inputs.WeightKg,
        AvoidedFoods = inputs.AvoidedFoods, IncludeFoodBasket = inputs.IncludeFoodBasket
    };

    private static SurveySectionReadiness Section(string status, string next, IReadOnlyList<string>? missing = null,
        bool needsConsent = false, IReadOnlyList<string>? warnings = null) => new(status, missing ?? [], needsConsent, next, warnings ?? []);

    private static AppException Conflict() => new(409, "Bản khảo sát đã thay đổi. Hãy tải lại trước khi lưu.");
}
