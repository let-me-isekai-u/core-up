using System.Data;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Infrastructure.Premium;

public sealed class RecoveryScheduleService(CoreUpDbContext db, TimeProvider clock)
{
    public async Task<CalendarResponse> GetAsync(Guid userId, string? timeZoneId, CalendarPeriod period,
        DateOnly? date, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await PremiumAccess.RequireAsync(db, userId, now, ct);
        var zone = CoreLocalCalendar.Zone(timeZoneId);
        var today = CoreLocalCalendar.LocalDate(now, zone);
        var anchor = date ?? today;
        if (anchor.Year is < 1900 or > 9998 || !Enum.IsDefined(period))
            throw new AppException(400, "Ngày hoặc kiểu lịch không hợp lệ.");
        var first = period switch
        {
            CalendarPeriod.Week => CoreLocalCalendar.WeekStart(anchor),
            CalendarPeriod.Month => new DateOnly(anchor.Year, anchor.Month, 1),
            _ => anchor
        };
        var count = period switch
        {
            CalendarPeriod.Week => 7,
            CalendarPeriod.Month => DateTime.DaysInMonth(anchor.Year, anchor.Month),
            _ => 1
        };
        var last = first.AddDays(count - 1);
        var scheduled = await db.CoreCalendarDays.AsNoTracking().Where(x => x.UserId == userId && x.IsCurrent)
            .OrderBy(x => x.LocalDate).ToListAsync(ct);
        var attended = await db.WorkoutSessions.AsNoTracking()
            .Where(x => x.UserId == userId && x.ScheduleDayId != null && x.Status == WorkoutSessionStatus.Completed)
            .ToDictionaryAsync(x => x.ScheduleDayId!.Value, x => x.Id, ct);
        var actual = (await ActualDatesAsync(db, userId, zone, first, last, ct))
            .GroupBy(x => x).ToDictionary(x => x.Key, x => x.Count());
        var byDate = scheduled.ToDictionary(x => x.LocalDate);
        var days = Enumerable.Range(0, count).Select(first.AddDays).Select(day =>
        {
            var row = byDate.GetValueOrDefault(day);
            var completed = row is not null && attended.TryGetValue(row.Id, out var sessionId) ? sessionId : (Guid?)null;
            return MapDay(day, zone, now, row, completed, actual.GetValueOrDefault(day));
        }).ToArray();
        var streak = 0;
        foreach (var row in scheduled.Where(x => x.Kind == CoreDayKind.Workout).Reverse())
        {
            if (attended.ContainsKey(row.Id)) { streak++; continue; }
            if (row.LocalDate < CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(row.TimeZoneId))) break;
        }
        var checkIns = await db.WeeklyCheckIns.AsNoTracking()
            .Where(x => x.UserId == userId && x.LocalDate >= first && x.LocalDate <= last).OrderBy(x => x.LocalDate)
            .Select(x => new CalendarCheckInPoint(x.Id, x.LocalDate, x.TimeZoneId, x.RecordedAtUtc, x.WeightKg, x.WaistCm)).ToArrayAsync(ct);
        var completedCount = days.Count(x => x.Status == ScheduleStatus.Completed);
        var remaining = days.Count(x => x.Status == ScheduleStatus.Workout);
        var planned = completedCount + remaining + days.Count(x => x.Status == ScheduleStatus.Missed);
        var review = planned == 0 ? "Chưa có buổi Core lên lịch trong khoảng này."
            : $"Đã hoàn thành {completedCount}/{planned} buổi theo lịch; còn {remaining} buổi đến hạn.";
        return new(zone.Id, today, first, last, days, planned, completedCount, remaining,
            days.Sum(x => x.ActualCompletedSessions), streak, checkIns, review);
    }

    public async Task<CoachScheduleResponse> GetCoachTodayAsync(Guid userId, string? timeZoneId, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await PremiumAccess.RequireAsync(db, userId, now, ct);
        var deviceZone = CoreLocalCalendar.Zone(timeZoneId);
        var scheduled = await db.CoreCalendarDays.AsNoTracking().Where(x => x.UserId == userId && x.IsCurrent)
            .OrderBy(x => x.LocalDate).ToArrayAsync(ct);
        var day = scheduled.LastOrDefault(x => x.LocalDate == CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(x.TimeZoneId)));
        var anchor = day ?? scheduled.LastOrDefault();
        var zone = anchor is null ? deviceZone : CoreLocalCalendar.Zone(anchor.TimeZoneId);
        var today = CoreLocalCalendar.LocalDate(now, zone);
        if (anchor is null)
        {
            var accepted = await db.TrainingProposals.AnyAsync(x => x.UserId == userId && x.State == ProposalState.Accepted, ct);
            var status = accepted ? "SyncRequired" : (await db.TrainingProposals.AsNoTracking()
                .Where(x => x.UserId == userId && (x.State == ProposalState.Pending || x.State == ProposalState.Deferred))
                .OrderByDescending(x => x.CreatedAtUtc).ThenByDescending(x => x.Id)
                .Select(x => (ProposalState?)x.State).FirstOrDefaultAsync(ct)) switch
                {
                    ProposalState.Pending => "ProposalPending",
                    ProposalState.Deferred => "ProposalDeferred",
                    _ => "Unplanned"
                };
            return new(status, zone.Id, today, null, null, null, null, false);
        }

        var planDays = scheduled.Where(x => x.WorkoutPlanId == anchor.WorkoutPlanId).ToArray();
        var starts = planDays[0].LocalDate;
        var ends = planDays[^1].LocalDate;
        var planName = await db.WorkoutPlans.Where(x => x.Id == anchor.WorkoutPlanId && x.UserId == userId)
            .Select(x => x.Name).SingleOrDefaultAsync(ct);
        if (day is null)
            return new(today < starts ? "StartsLater" : today > ends ? "Ended" : "SyncRequired",
                zone.Id, today, starts, ends, planName, null, false);

        var completed = await db.WorkoutSessions.AsNoTracking()
            .Where(x => x.UserId == userId && x.ScheduleDayId == day.Id && x.Status == WorkoutSessionStatus.Completed)
            .Select(x => (Guid?)x.Id).SingleOrDefaultAsync(ct);
        var actual = (await ActualDatesAsync(db, userId, zone, today, today, ct)).Length;
        var result = MapDay(today, zone, now, day, completed, actual);
        var extraAllowed = (result.Status is ScheduleStatus.Rest or ScheduleStatus.Recovery or ScheduleStatus.Completed) &&
            await CanOfferExtraWorkoutAsync(userId, now, ct);
        return new(result.Status.ToString(), zone.Id, today, starts, ends, planName, result, extraAllowed);
    }

    private async Task<bool> CanOfferExtraWorkoutAsync(Guid userId, DateTime now, CancellationToken ct)
    {
        var recovery = await db.WeeklyCheckIns.AsNoTracking().Where(x => x.UserId == userId)
            .OrderByDescending(x => x.RecordedAtUtc).FirstOrDefaultAsync(ct);
        if (recovery is not { Recovery: RecoveryRating.Recovered, PainOrLimitation: false } ||
            recovery.RecordedAtUtc <= now.AddDays(-14) || recovery.Fatigue >= 4)
            return false;

        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        if (profile is null || FitnessAssessmentScoring.FromProfile(profile) is not { HasSafetyConcern: false } assessment)
            return false;
        var levels = assessment.AllowedLevels.ToArray();
        return await db.WorkoutPlans.AnyAsync(x => x.UserId == userId && x.IsActive && !x.IsPremium &&
                levels.Contains(x.Difficulty) &&
                x.Exercises.Any() && x.Exercises.All(e => e.Exercise.IsActive && e.Exercise.MuscleGroup == "Core"), ct);
    }

    private static CalendarDayResponse MapDay(DateOnly date, TimeZoneInfo zone, DateTime now, CoreCalendarDay? row,
        Guid? completed, int actual)
    {
        var status = row?.Kind switch
        {
            CoreDayKind.Workout when completed.HasValue => ScheduleStatus.Completed,
            CoreDayKind.Workout when row.LocalDate < CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(row.TimeZoneId)) => ScheduleStatus.Missed,
            CoreDayKind.Workout => ScheduleStatus.Workout,
            CoreDayKind.Rest => ScheduleStatus.Rest,
            CoreDayKind.Recovery => ScheduleStatus.Recovery,
            CoreDayKind.Rescheduled => ScheduleStatus.Rescheduled,
            _ => ScheduleStatus.Unplanned
        };
        return new(date, row?.TimeZoneId ?? zone.Id, status, row?.Id,
            row?.Kind == CoreDayKind.Workout ? row.WorkoutPlanId : null, completed, row?.RescheduledTo, actual);
    }

    public async Task RescheduleAsync(Guid userId, Guid dayId, RescheduleRequest request, CancellationToken ct)
    {
        await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var now = clock.GetUtcNow().UtcDateTime;
        var entitlement = await PremiumAccess.RequireAsync(db, userId, now, ct);
        var row = await db.CoreCalendarDays.SingleOrDefaultAsync(x => x.UserId == userId && x.Id == dayId && x.IsCurrent, ct)
            ?? throw new AppException(404, "Không tìm thấy ngày trong lịch.");
        if (row.Kind == CoreDayKind.Rescheduled && row.RescheduledTo == request.LocalDate) return;
        var zone = CoreLocalCalendar.Zone(row.TimeZoneId);
        var today = CoreLocalCalendar.LocalDate(now, zone);
        if (row.Kind != CoreDayKind.Workout || row.LocalDate <= today || request.LocalDate <= today)
            throw new AppException(409, "Chỉ có thể dời buổi tập tương lai sang một ngày tương lai.");
        await ScheduledTrainingFreshness.RequireAsync(db, userId, row.WorkoutPlanId, entitlement.Revision, now, ct);
        var target = await db.CoreCalendarDays.SingleOrDefaultAsync(x => x.UserId == userId && x.IsCurrent &&
            x.LocalDate == request.LocalDate && x.TimeZoneId == row.TimeZoneId && x.WorkoutPlanId == row.WorkoutPlanId, ct);
        if (target is null || target.Kind is not (CoreDayKind.Rest or CoreDayKind.Recovery))
            throw new AppException(409, "Hãy chọn ngày nghỉ hoặc phục hồi còn trống trong lịch hiện tại.");
        var otherWorkouts = await db.CoreCalendarDays.AsNoTracking().Where(x => x.UserId == userId && x.IsCurrent &&
            x.Id != row.Id && x.Kind == CoreDayKind.Workout).Select(x => x.LocalDate).ToListAsync(ct);
        await EnsureRestAsync(db, userId, zone, row.LocalDate, target.LocalDate, otherWorkouts.Append(target.LocalDate), ct);
        row.Kind = CoreDayKind.Rescheduled;
        row.RescheduledTo = target.LocalDate;
        target.Kind = CoreDayKind.Workout;
        db.AdminAuditEvents.Add(new() { Id = Guid.NewGuid(), TargetUserId = userId, Action = "CoreWorkoutRescheduled",
            PreviousState = row.Id.ToString(), NewState = target.Id.ToString(), Reason = "UserConfirmed", CreatedAt = now });
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);
    }

    internal static async Task EnsureRestAsync(CoreUpDbContext db, Guid userId, TimeZoneInfo zone,
        DateOnly firstChanged, DateOnly lastChanged, IEnumerable<DateOnly> planned, CancellationToken ct)
    {
        var first = (firstChanged <= lastChanged ? firstChanged : lastChanged).AddDays(-6);
        var last = (firstChanged >= lastChanged ? firstChanged : lastChanged).AddDays(6);
        var actual = await ActualDatesAsync(db, userId, zone, first, last, ct);
        if (CoreLocalCalendar.ViolatesRollingRest(planned.Where(x => x >= first && x <= last).Concat(actual)))
            throw new AppException(422, "Lịch cần ít nhất một ngày nghỉ Core trong mỗi bảy ngày liên tiếp.");
    }

    private static async Task<DateOnly[]> ActualDatesAsync(CoreUpDbContext db, Guid userId, TimeZoneInfo zone,
        DateOnly first, DateOnly last, CancellationToken ct)
    {
        // Bound by UTC with a buffer for offsets, then project the actual instants into the handset's zone.
        var fromUtc = first.AddDays(-2).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc);
        var untilUtc = last.AddDays(3).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc);
        var times = await db.WorkoutSessions.AsNoTracking().Where(x => x.UserId == userId &&
            x.Status == WorkoutSessionStatus.Completed && x.CompletedAt >= fromUtc && x.CompletedAt < untilUtc)
            .Select(x => x.CompletedAt!.Value).ToArrayAsync(ct);
        return times.Select(x => CoreLocalCalendar.LocalDate(x, zone)).Where(x => x >= first && x <= last).ToArray();
    }
}
