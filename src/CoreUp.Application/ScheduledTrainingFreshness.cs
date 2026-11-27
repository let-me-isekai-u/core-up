using CoreUp.Domain;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Application;

public static class ScheduledTrainingFreshness
{
    public static async Task RequireAsync(IApplicationDbContext db, Guid userId, Guid planId, int entitlementRevision,
        DateTime now, CancellationToken ct)
    {
        if (!await IsCurrentAsync(db, userId, planId, entitlementRevision, now, ct))
            throw new AppException(409, "Lịch Premium cần đánh giá lại. Hãy xem lại khảo sát và tạo đề xuất mới.");
    }

    public static async Task<bool> IsCurrentAsync(IApplicationDbContext db, Guid userId, Guid planId, int entitlementRevision,
        DateTime now, CancellationToken ct)
    {
        var proposal = await db.TrainingProposals.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId &&
            x.WorkoutPlanId == planId && x.State == ProposalState.Accepted, ct);
        if (proposal is null || proposal.EntitlementRevision != entitlementRevision) return false;
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        var assessment = profile is null ? null : FitnessAssessmentScoring.FromProfile(profile);
        if (profile is null || profile.UpdatedAt != proposal.ProfileVersionUtc || assessment is null || assessment.HasSafetyConcern)
            return false;
        var checkIn = await db.WeeklyCheckIns.AsNoTracking().Where(x => x.UserId == userId)
            .OrderByDescending(x => x.RecordedAtUtc).FirstOrDefaultAsync(ct);
        if (checkIn is null || checkIn.Id != proposal.CheckInId || checkIn.RecordedAtUtc <= now.AddDays(-14) ||
            checkIn.PainOrLimitation != false || checkIn.Recovery is not (RecoveryRating.Recovered or RecoveryRating.Partial))
            return false;
        return !await db.SurveyDrafts.AnyAsync(x => x.UserId == userId && x.Section == SurveySection.Training &&
            (x.Consent == SurveyConsent.Declined || x.UpdatedAtUtc > proposal.CreatedAtUtc), ct);
    }
}
