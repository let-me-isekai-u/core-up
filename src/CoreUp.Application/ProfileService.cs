using System.Text.Json;
using CoreUp.Domain;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Application;

public sealed class ProfileService(IApplicationDbContext db, WorkoutPlanService workoutPlans)
{
    public async Task<ProfileResponse> GetAsync(Guid userId, CancellationToken ct)
    {
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct)
            ?? throw new AppException(404, "Profile was not found.");
        return profile.ToResponse();
    }

    public async Task<ProfileResponse> AssessAsync(Guid userId, FitnessAssessmentRequest request, CancellationToken ct)
    {
        if (request.UserSelectedLevel is not FitnessLevel selected || !Enum.IsDefined(selected))
            throw new AppException(400, "Hãy xác nhận mức tập của bạn.");
        var result = FitnessAssessmentScoring.Evaluate(request.Answers, selected);
        FitnessAssessmentScoring.EnsureAllowedLevel(result, selected);
        if (selected > result.RecommendedLevel && !request.ConfirmHigherLevel)
            throw new AppException(400, "Mức chọn cao hơn gợi ý. Hãy đọc và xác nhận cảnh báo trước khi tiếp tục.");
        var user = await db.Users.SingleOrDefaultAsync(x => x.Id == userId, ct)
            ?? throw new AppException(404, "User was not found.");
        var profile = await db.UserProfiles.SingleOrDefaultAsync(x => x.UserId == userId, ct);
        var now = DateTime.UtcNow;
        if (profile is null)
        {
            profile = NewProfile(user, now);
            db.UserProfiles.Add(profile);
        }
        if (!string.IsNullOrWhiteSpace(request.FullName)) profile.FullName = request.FullName.Trim();
        profile.FitnessLevel = selected;
        profile.QuestionnaireVersion = FitnessAssessmentScoring.Version;
        profile.QuestionnaireAnswers = JsonSerializer.Serialize(request.Answers);
        profile.QuestionnaireCompletedAt = now;
        profile.UpdatedAt = now;
        // Skipping measurements neither writes fake values nor clears existing measurements.
        if (request.ShareMeasurements)
            ApplyMeasurements(profile, request.HeightCm, request.WeightKg, profile.TargetWeightKg);
        var draft = await db.SurveyDrafts.SingleOrDefaultAsync(x => x.UserId == userId && x.Section == SurveySection.Assessment, ct);
        if (draft is not null) db.SurveyDrafts.Remove(draft);
        // Replacing a plan only deactivates its old version. Existing session targets and history stay intact.
        var plan = await workoutPlans.ApplyStandardAsync(profile, ct);
        return profile.ToResponse(new(plan.Id, plan.Name, plan.Goal, plan.Difficulty,
            plan.EstimatedDurationMinutes, plan.IsActive, plan.IsGenerated, plan.Exercises.Count));
    }

    public async Task<ProfileResponse> UpdateMeasurementsAsync(Guid userId, MeasurementsRequest request, CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        var profile = await db.UserProfiles.SingleOrDefaultAsync(x => x.UserId == userId, ct);
        if (profile is null)
        {
            if (request.HeightCm is null && request.WeightKg is null && request.TargetWeightKg is null)
                throw new AppException(400, "Nhập ít nhất một số đo hoặc chọn Để sau.");
            var user = await db.Users.AsNoTracking().SingleOrDefaultAsync(x => x.Id == userId, ct)
                ?? throw new AppException(404, "User was not found.");
            profile = NewProfile(user, now);
            db.UserProfiles.Add(profile);
        }
        if (ApplyMeasurements(profile, request.HeightCm, request.WeightKg, request.TargetWeightKg))
            await MarkMeasurementUpdateAsync(db, profile, now, ct);
        await db.SaveChangesAsync(ct);
        return profile.ToResponse();
    }

    private static UserProfile NewProfile(User user, DateTime now) => new()
    {
        Id = Guid.NewGuid(), UserId = user.Id, FullName = user.Username,
        Goal = FitnessGoal.BuildMuscle, TrainingDaysPerWeek = 3,
        PreferredWorkoutDurationMinutes = 20, CreatedAt = now
    };

    // Legacy profile endpoints remain available; level changes use the questionnaire endpoint.
    public async Task<ProfileResponse> CreateAsync(Guid userId, ProfileRequest request, CancellationToken ct)
    {
        if (await db.UserProfiles.AnyAsync(x => x.UserId == userId, ct))
            throw new AppException(409, "Profile already exists. Use PUT to update it.");
        if (!await db.Users.AnyAsync(x => x.Id == userId, ct))
            throw new AppException(404, "User was not found.");
        var profile = new UserProfile { Id = Guid.NewGuid(), UserId = userId, CreatedAt = DateTime.UtcNow };
        Apply(profile, request);
        db.UserProfiles.Add(profile);
        await db.SaveChangesAsync(ct);
        // No standard plan until the user explicitly completes the assessment.
        return profile.ToResponse();
    }

    public async Task<ProfileResponse> UpdateAsync(Guid userId, ProfileRequest request, CancellationToken ct)
    {
        var profile = await db.UserProfiles.SingleOrDefaultAsync(x => x.UserId == userId, ct)
            ?? throw new AppException(404, "Profile was not found.");
        if (request.FitnessLevel != profile.FitnessLevel)
            throw new AppException(400, "Đổi mức tập qua questionnaire để xem gợi ý và xác nhận.");
        Apply(profile, request);
        profile.UpdatedAt = DateTime.UtcNow;
        await db.SaveChangesAsync(ct);
        return profile.ToResponse();
    }

    private bool ApplyMeasurements(UserProfile profile, decimal? height, decimal? weight, decimal? target)
    {
        height = RoundMeasurement(height);
        weight = RoundMeasurement(weight);
        target = RoundMeasurement(target);
        var changed = profile.HeightCm != height || profile.WeightKg != weight || profile.TargetWeightKg != target;
        if (weight.HasValue && profile.WeightKg != weight)
            db.WeightRecords.Add(new WeightRecord
            {
                Id = Guid.NewGuid(), UserId = profile.UserId, WeightKg = weight.Value, RecordedAt = DateTime.UtcNow
            });
        profile.HeightCm = height;
        profile.WeightKg = weight;
        profile.TargetWeightKg = target;
        profile.Bmi = BmiCalculator.FromProfileMeasurements(height, weight);
        profile.BmiCategory = BmiCalculator.ClassifyAdult(profile.Bmi, profile.DateOfBirth, DateOnly.FromDateTime(DateTime.UtcNow));
        return changed;
    }

    internal static decimal? RoundMeasurement(decimal? value) =>
        value is decimal number ? Math.Round(number, 2, MidpointRounding.AwayFromZero) : null;

    internal static async Task MarkMeasurementUpdateAsync(IApplicationDbContext db, UserProfile profile, DateTime now, CancellationToken ct)
    {
        // Only carry forward proposals based on the current profile version. Their training inputs,
        // decisions and schedules are unchanged. The timestamp still invalidates stale REE inputs.
        var version = profile.UpdatedAt;
        var proposals = await db.TrainingProposals.Where(x => x.UserId == profile.UserId && x.ProfileVersionUtc == version &&
            x.State != ProposalState.Rejected).ToListAsync(ct);
        foreach (var proposal in proposals) proposal.ProfileVersionUtc = now;
        profile.UpdatedAt = now;
    }

    private void Apply(UserProfile profile, ProfileRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.FullName) || !Enum.IsDefined(request.FitnessLevel) || !Enum.IsDefined(request.Goal))
            throw new AppException(400, "Tên và mức tập/mục tiêu không hợp lệ.");
        profile.FullName = request.FullName.Trim();
        profile.DateOfBirth = request.DateOfBirth;
        profile.Gender = request.Gender;
        ApplyMeasurements(profile, request.HeightCm, request.WeightKg, request.TargetWeightKg);
        profile.FitnessLevel = request.FitnessLevel;
        profile.Goal = request.Goal;
        profile.TrainingDaysPerWeek = request.TrainingDaysPerWeek;
        profile.PreferredWorkoutDurationMinutes = request.PreferredWorkoutDurationMinutes;
    }
}
