using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Infrastructure.Premium;

public sealed class TrainingRecommendationService(CoreUpDbContext db, TimeProvider clock)
{
    public const string ConsentVersion = "training-v1";
    public const string RuleVersion = "core-premium-conservative-v1";
    public const string CatalogVersion = "core-16-2026-10-22";

    private static readonly DayOfWeek[] DefaultDays = [DayOfWeek.Monday, DayOfWeek.Wednesday, DayOfWeek.Friday];
    private static readonly string[] Evidence = ["https://doi.org/10.1249/MSS.0000000000003897",
        "https://pubmed.ncbi.nlm.nih.gov/21804427/"];

    public async Task<TrainingProposalResponse> CreateAsync(Guid userId, TrainingProposalRequest request, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        var entitlement = await PremiumAccess.RequireAsync(db, userId, now, ct);
        if (!Validator.TryValidateObject(request, new(request), null, true) ||
            (request.Goal.HasValue && !Enum.IsDefined(request.Goal.Value)))
            throw new AppException(400, "Dữ liệu đề xuất không hợp lệ.");
        if (await HasDeclinedAsync(userId, ct))
            return Unavailable("InsufficientData", ["trainingConsent"], []);
        var result = await EvaluateAsync(userId, request, now, ct);
        if (result.Preview is not TrainingPreview preview) return result.Response;
        var proposal = new TrainingProposal
        {
            Id = Guid.NewGuid(), UserId = userId, CreatedAtUtc = now, CheckInId = result.CheckInId!.Value,
            ProfileVersionUtc = result.ProfileVersionUtc, BaseAcceptedProposalId = await LatestAcceptedId(userId, ct),
            BaseRescheduleId = await LatestRescheduleId(userId, ct),
            EntitlementRevision = entitlement.Revision, Snapshot = JsonSerializer.Serialize(preview)
        };
        db.TrainingProposals.Add(proposal);
        await db.SaveChangesAsync(ct);
        return Map(proposal, preview);
    }

    internal async Task<TrainingProposalResponse> InspectAsync(Guid userId, TrainingProposalRequest request, DateTime now, CancellationToken ct) =>
        (await EvaluateAsync(userId, request, now, ct)).Response;

    private async Task<TrainingEvaluation> EvaluateAsync(Guid userId, TrainingProposalRequest request, DateTime now, CancellationToken ct)
    {
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        var assessment = profile is null ? null : FitnessAssessmentScoring.FromProfile(profile);
        var checkIn = await LatestCheckIn(userId, ct);
        var missing = new List<string>();
        if (request.ConsentVersion != ConsentVersion) missing.Add("trainingConsent");
        if (assessment is null) missing.Add("confirmedAssessment");
        if (checkIn is null || checkIn.RecordedAtUtc <= now.AddDays(-14)) missing.Add("recentRecoveryCheckIn");
        else
        {
            if (checkIn.Recovery is null) missing.Add("recovery");
            if (checkIn.PainOrLimitation is null) missing.Add("painOrLimitation");
        }
        if (request.PreferredMinutes == 0) missing.Add("preferredMinutes");
        if (string.IsNullOrEmpty(request.TimeZoneId)) missing.Add("timeZoneId");
        if (missing.Count > 0) return new(Unavailable("InsufficientData", missing, []));
        var zone = CoreLocalCalendar.Zone(request.TimeZoneId);
        if (assessment!.Answers[6] != 0 || checkIn!.PainOrLimitation == true)
            return new(Unavailable("NeedsReview", [], ["Dừng các động tác gây đau và trao đổi với chuyên viên y tế trước khi bắt đầu hoặc tăng mức tập."]));
        FitnessAssessmentScoring.EnsureAllowedLevel(assessment, profile!.FitnessLevel);

        var history = (await db.WorkoutSessions.AsNoTracking().Include(x => x.Exercises)
            .Where(x => x.UserId == userId && x.Status == WorkoutSessionStatus.Completed && x.CompletedAt >= now.AddDays(-28))
            .OrderByDescending(x => x.CompletedAt).Take(20).ToListAsync(ct))
            .Where(WorkoutSessionService.IsValidCompleted).Take(2).ToArray();

        var available = request.AvailableWeekdays is null ? checkIn.AvailabilityMask : CoreLocalCalendar.Mask(request.AvailableWeekdays);
        var days = DefaultDays.Where(day => available is null || (available.Value & (1 << (int)day)) != 0)
            .Concat(available is int mask ? CoreLocalCalendar.Weekdays(mask) : []).Distinct().Take(3).ToArray();
        var reasons = new List<string> { "Giáo trình Core theo mức đã xác nhận và thời gian rảnh của bạn." };
        if ((request.Goal ?? profile.Goal) == FitnessGoal.LoseWeight)
            reasons.Add("Tập Core hỗ trợ mục tiêu vận động. Số đo vòng eo không được dùng để tăng liều bài.");
        var warnings = new List<string> { "Giữ cách đếm hai bên theo hướng dẫn bài. Nghỉ hoặc dừng khi đau hay mất kiểm soát kỹ thuật." };
        if (assessment.Answers[0] == 0)
            reasons.Add("Bạn báo chưa từng tập Core. Giữ liều mặc định của bài và hạn chế lịch khởi đầu.");
        var needsRecovery = checkIn.Recovery != RecoveryRating.Recovered || checkIn.Fatigue >= 4 ||
            (history.Length == 2 && checkIn.Rpe >= 8);
        if (needsRecovery || assessment.Answers[0] == 0) days = days.Take(2).ToArray();
        if (checkIn.Recovery == RecoveryRating.NotRecovered) days = [];
        if (needsRecovery) warnings.Add("Phản hồi gần đây ưu tiên thêm thời gian phục hồi. Buổi bỏ lỡ không được tự dồn lịch.");
        if (history.Length < 2) warnings.Add("Chưa đủ hai buổi có dữ liệu hợp lệ để đánh giá thay đổi tải.");
        if (checkIn.Rpe is null) warnings.Add("Chưa có mức gắng sức tự báo.");
        var generated = await CatalogAsync(profile, ct);
        var selected = generated.TakeWhile((_, index) =>
            WorkoutPlanGenerator.EstimateMinutes(generated.Take(index + 1).ToArray()) <= request.PreferredMinutes).ToArray();
        if (selected.Length == 0 || days.Length == 0)
            return new(Unavailable("NeedsReview", [], [days.Length == 0 ? "Bạn báo chưa hồi phục. Hãy nghỉ Core và check-in lại khi phù hợp."
                : "Thời lượng đã chọn quá ngắn cho liều mặc định; có thể chọn thời lượng dài hơn."]));
        var start = CoreLocalCalendar.LocalDate(now, zone).AddDays(1);
        var proposedDays = Enumerable.Range(0, 28).Select(offset => start.AddDays(offset))
            .Select(date => new ProposalDay(date, days.Contains(date.DayOfWeek) ? CoreDayKind.Workout :
                needsRecovery || days.Contains(date.AddDays(-1).DayOfWeek) ? CoreDayKind.Recovery : CoreDayKind.Rest)).ToArray();
        if (CoreLocalCalendar.ViolatesRollingRest(proposedDays.Where(x => x.Kind == CoreDayKind.Workout).Select(x => x.LocalDate)))
            throw new AppException(422, "Lịch đề xuất cần ngày nghỉ Core.");
        var preview = new TrainingPreview(zone.Id, profile.FitnessLevel, request.Goal ?? profile.Goal,
            WorkoutPlanGenerator.EstimateMinutes(selected), selected.Select((x, i) => new ProposalExercise(
                x.Exercise.Id, x.Exercise.Slug, x.Exercise.Name, i + 1, x.Sets, x.Reps, x.DurationSeconds, x.RestSeconds)).ToArray(),
            proposedDays, RuleVersion, CatalogVersion, ConsentVersion, now, profile.QuestionnaireCompletedAt!.Value,
            checkIn.RecordedAtUtc, history.FirstOrDefault()?.CompletedAt, history.Length, reasons, warnings, Evidence);
        return new(new("Ready", null, null, null, null, null, preview, [], warnings), checkIn.Id, profile.UpdatedAt);
    }

    private sealed record TrainingEvaluation(TrainingProposalResponse Response, Guid? CheckInId = null, DateTime? ProfileVersionUtc = null)
    {
        public TrainingPreview? Preview => Response.Preview;
    }

    internal Task<bool> HasDeclinedAsync(Guid userId, CancellationToken ct) => db.SurveyDrafts.AnyAsync(
        x => x.UserId == userId && x.Section == SurveySection.Training && x.Consent == SurveyConsent.Declined, ct);

    public async Task<ResumableTrainingProposal> GetResumableAsync(Guid userId, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        var entitlement = await PremiumAccess.RequireAsync(db, userId, now, ct);
        var row = await db.TrainingProposals.AsNoTracking()
            .Where(x => x.UserId == userId && (x.State == ProposalState.Pending || x.State == ProposalState.Deferred))
            .OrderByDescending(x => x.CreatedAtUtc).ThenByDescending(x => x.Id).FirstOrDefaultAsync(ct);
        if (row is null) return new("None", null);
        var preview = Read(row);
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        if (!await IsCurrentAsync(row, preview, profile, entitlement.Revision, now, ct) ||
            !await MatchesCatalogAsync(preview, profile!, ct)) return new("Stale", null);
        return new("Available", Map(row, preview));
    }

    public async Task<TrainingProposalResponse> GetAsync(Guid userId, Guid id, CancellationToken ct)
    {
        await PremiumAccess.RequireAsync(db, userId, clock.GetUtcNow().UtcDateTime, ct);
        var row = await Find(userId, id, ct);
        return Map(row, Read(row));
    }

    public async Task<TrainingProposalResponse> DecideAsync(Guid userId, Guid id, ProposalDecision? decision, CancellationToken ct)
    {
        if (decision is null || !Enum.IsDefined(decision.Value)) throw new AppException(400, "Cần chọn Accept, Reject hoặc Defer.");
        await using var tx = db.Database.CurrentTransaction is null
            ? await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct) : null;
        var now = clock.GetUtcNow().UtcDateTime;
        var entitlement = await PremiumAccess.RequireAsync(db, userId, now, ct);
        var row = await Find(userId, id, ct);
        var preview = Read(row);
        var state = decision switch
        {
            ProposalDecision.Accept => ProposalState.Accepted,
            ProposalDecision.Reject => ProposalState.Rejected,
            _ => ProposalState.Deferred
        };
        if (row.State == state) return Map(row, preview);
        if (row.State is ProposalState.Accepted or ProposalState.Rejected)
            throw new AppException(409, "Đề xuất đã có quyết định cuối cùng.");
        if (state == ProposalState.Accepted)
        {
            var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
            var zone = CoreLocalCalendar.Zone(preview.TimeZoneId);
            var today = CoreLocalCalendar.LocalDate(now, zone);
            if (!await IsCurrentAsync(row, preview, profile, entitlement.Revision, now, ct))
                throw new AppException(409, "Đề xuất đã cũ. Hãy tạo đề xuất mới.");
            if (!await MatchesCatalogAsync(preview, profile!, ct))
                throw new AppException(409, "Danh mục bài đã thay đổi. Hãy tạo đề xuất mới.");
            var currentDays = await db.CoreCalendarDays.Where(x => x.UserId == userId && x.IsCurrent).ToListAsync(ct);
            var replaced = currentDays.Where(x => x.LocalDate > today && x.LocalDate >
                CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(x.TimeZoneId))).ToArray();
            if (preview.Days.Any(x => currentDays.Except(replaced).Any(y => y.LocalDate == x.LocalDate)))
                throw new AppException(409, "Lịch chồng lên một ngày đã đến hạn trong múi giờ trước.");
            await RecoveryScheduleService.EnsureRestAsync(db, userId, zone, preview.Days[0].LocalDate,
                preview.Days[^1].LocalDate, currentDays.Except(replaced).Where(x => x.Kind == CoreDayKind.Workout).Select(x => x.LocalDate)
                    .Concat(preview.Days.Where(x => x.Kind == CoreDayKind.Workout).Select(x => x.LocalDate)), ct);
            foreach (var day in replaced) day.IsCurrent = false;
            await db.SaveChangesAsync(ct);

            var plan = new WorkoutPlan
            {
                Id = Guid.NewGuid(), UserId = userId, Name = "Premium Core Plan", Description = RuleVersion,
                Goal = preview.Goal, Difficulty = preview.Level, EstimatedDurationMinutes = preview.EstimatedMinutes,
                IsPremium = true, IsGenerated = true, CreatedAt = now
            };
            foreach (var x in preview.Exercises)
                plan.Exercises.Add(new() { Id = Guid.NewGuid(), ExerciseId = x.ExerciseId, Order = x.Order,
                    Sets = x.Sets, Reps = x.Reps, DurationSeconds = x.DurationSeconds, RestSeconds = x.RestSeconds });
            db.WorkoutPlans.Add(plan);
            db.CoreCalendarDays.AddRange(preview.Days.Select(x => new CoreCalendarDay
            {
                Id = Guid.NewGuid(), UserId = userId, WorkoutPlanId = plan.Id, LocalDate = x.LocalDate,
                TimeZoneId = zone.Id, Kind = x.Kind, CreatedAtUtc = now
            }));
            row.WorkoutPlanId = plan.Id;
            db.AdminAuditEvents.Add(new() { Id = Guid.NewGuid(), TargetUserId = userId,
                Action = "TrainingProposalAccepted", NewState = plan.Id.ToString(), PreviousState = row.State.ToString(),
                Reason = row.Id.ToString(), CreatedAt = now });
        }
        row.State = state;
        row.DecidedAtUtc = now;
        await db.SaveChangesAsync(ct);
        if (tx is not null) await tx.CommitAsync(ct);
        return Map(row, preview);
    }

    private async Task<bool> IsCurrentAsync(TrainingProposal row, TrainingPreview preview, UserProfile? profile,
        int entitlementRevision, DateTime now, CancellationToken ct)
    {
        if (preview.Days[0].LocalDate <= CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(preview.TimeZoneId)) ||
            preview.RuleVersion != RuleVersion || preview.CatalogVersion != CatalogVersion || preview.ConsentVersion != ConsentVersion ||
            profile is null || profile.UpdatedAt != row.ProfileVersionUtc || entitlementRevision != row.EntitlementRevision ||
            await db.SurveyDrafts.AnyAsync(x => x.UserId == row.UserId && x.Section == SurveySection.Training &&
                (x.Consent == SurveyConsent.Declined || x.UpdatedAtUtc > row.CreatedAtUtc), ct)) return false;
        var checkIn = await LatestCheckIn(row.UserId, ct);
        return checkIn is not null && checkIn.Id == row.CheckInId && checkIn.RecordedAtUtc > now.AddDays(-14) &&
            checkIn.PainOrLimitation == false && checkIn.Recovery is RecoveryRating.Recovered or RecoveryRating.Partial &&
            await LatestAcceptedId(row.UserId, ct) == row.BaseAcceptedProposalId &&
            await LatestRescheduleId(row.UserId, ct) == row.BaseRescheduleId;
    }

    private async Task<TrainingProposal> Find(Guid userId, Guid id, CancellationToken ct) =>
        await db.TrainingProposals.SingleOrDefaultAsync(x => x.UserId == userId && x.Id == id, ct)
        ?? throw new AppException(404, "Không tìm thấy đề xuất.");

    private Task<Guid?> LatestAcceptedId(Guid userId, CancellationToken ct) =>
        db.TrainingProposals.Where(x => x.UserId == userId && x.State == ProposalState.Accepted)
            .OrderByDescending(x => x.DecidedAtUtc).Select(x => (Guid?)x.Id).FirstOrDefaultAsync(ct);

    private Task<Guid?> LatestRescheduleId(Guid userId, CancellationToken ct) =>
        db.AdminAuditEvents.Where(x => x.TargetUserId == userId && x.Action == "CoreWorkoutRescheduled")
            .OrderByDescending(x => x.CreatedAt).ThenByDescending(x => x.Id).Select(x => (Guid?)x.Id).FirstOrDefaultAsync(ct);

    private Task<WeeklyCheckIn?> LatestCheckIn(Guid userId, CancellationToken ct) =>
        db.WeeklyCheckIns.AsNoTracking().Where(x => x.UserId == userId).OrderByDescending(x => x.RecordedAtUtc).FirstOrDefaultAsync(ct);

    private async Task<bool> MatchesCatalogAsync(TrainingPreview preview, UserProfile profile, CancellationToken ct)
    {
        var current = await CatalogAsync(profile, ct);
        return preview.Exercises.All(x => current.Any(c => c.Exercise.Id == x.ExerciseId &&
            c.Sets == x.Sets && c.Reps == x.Reps && c.DurationSeconds == x.DurationSeconds && c.RestSeconds == x.RestSeconds));
    }

    private async Task<IReadOnlyList<GeneratedExercise>> CatalogAsync(UserProfile profile, CancellationToken ct)
    {
        var catalog = await db.Exercises.AsNoTracking().Where(x => x.IsActive && x.MuscleGroup == "Core").ToListAsync(ct);
        var template = WorkoutPlanGenerator.Generate(profile, catalog);
        var reviewed = WorkoutPlanGenerator.Generate(profile, ExerciseSeed.All);
        if (!template.Zip(reviewed).All(pair => pair.First.Exercise.Id == pair.Second.Exercise.Id &&
            pair.First.Sets == pair.Second.Sets && pair.First.Reps == pair.Second.Reps &&
            pair.First.DurationSeconds == pair.Second.DurationSeconds && pair.First.RestSeconds == pair.Second.RestSeconds &&
            pair.First.Exercise.ExerciseType == pair.Second.Exercise.ExerciseType))
            throw new AppException(422, "Danh mục chưa khớp liều Premium đã phê duyệt.");
        return template;
    }

    private static TrainingPreview Read(TrainingProposal row) => JsonSerializer.Deserialize<TrainingPreview>(row.Snapshot)!;
    private static TrainingProposalResponse Map(TrainingProposal row, TrainingPreview preview) =>
        new("Ready", row.Id, row.State, row.CreatedAtUtc, row.DecidedAtUtc, row.WorkoutPlanId, preview, [], preview.Warnings);
    private static TrainingProposalResponse Unavailable(string status, IReadOnlyList<string> missing, IReadOnlyList<string> warnings) =>
        new(status, null, null, null, null, null, null, missing, warnings);
}
