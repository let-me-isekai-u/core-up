using CoreUp.Domain;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Application;

public sealed class WorkoutSessionService(IApplicationDbContext db, TimeProvider? clock = null)
{
    private DateTime UtcNow => (clock ?? TimeProvider.System).GetUtcNow().UtcDateTime;

    public async Task<WorkoutSessionResponse> StartAsync(Guid userId, StartWorkoutRequest request, CancellationToken ct)
    {
        var entitlement = request.ScheduleDayId.HasValue
            ? await PremiumAccess.RequireAsync(db, userId, UtcNow, ct) : null;
        if (request.RequestId is Guid requestId)
        {
            var previous = await Query().SingleOrDefaultAsync(x => x.UserId == userId && x.StartRequestId == requestId, ct);
            if (previous is not null)
                return previous.WorkoutPlanId == request.WorkoutPlanId && previous.ScheduleDayId == request.ScheduleDayId ? Map(previous)
                    : throw new AppException(409, "Request ID is already associated with another workout.");
        }

        var plan = await db.WorkoutPlans.AsNoTracking()
            .Include(x => x.Exercises).ThenInclude(x => x.Exercise)
            .SingleOrDefaultAsync(x => x.Id == request.WorkoutPlanId && x.UserId == userId, ct)
            ?? throw new AppException(404, "Workout plan was not found.");

        if (plan.IsPremium)
        {
            var now = UtcNow;
            var day = await db.CoreCalendarDays.AsNoTracking().SingleOrDefaultAsync(x =>
                x.Id == request.ScheduleDayId && x.UserId == userId && x.WorkoutPlanId == plan.Id && x.IsCurrent, ct);
            if (day is null || day.Kind != CoreDayKind.Workout ||
                CoreLocalCalendar.LocalDate(now, CoreLocalCalendar.Zone(day.TimeZoneId)) != day.LocalDate)
                throw new AppException(409, "Chỉ có thể bắt đầu buổi Premium đã lên lịch hôm nay.");
            var recovery = await db.WeeklyCheckIns.AsNoTracking().Where(x => x.UserId == userId)
                .OrderByDescending(x => x.RecordedAtUtc).FirstOrDefaultAsync(ct);
            if (recovery is null || recovery.PainOrLimitation != false || recovery.Recovery is null or RecoveryRating.NotRecovered ||
                recovery.RecordedAtUtc <= now.AddDays(-14))
                throw new AppException(409, "Cần phản hồi phục hồi gần đây trước khi bắt đầu buổi Premium.");
            var existing = await Query().SingleOrDefaultAsync(x => x.UserId == userId && x.ScheduleDayId == day.Id &&
                x.Status != WorkoutSessionStatus.Cancelled, ct);
            if (existing is not null) return Map(existing);
            await ScheduledTrainingFreshness.RequireAsync(db, userId, plan.Id, entitlement!.Revision, now, ct);
        }
        else if (request.ScheduleDayId.HasValue)
            throw new AppException(400, "Mã lịch chỉ áp dụng cho buổi tập Premium.");

        if (!plan.IsPremium && !plan.IsActive)
            throw new AppException(409, "Giáo trình đã đổi. Hãy tải lại kế hoạch đang hoạt động.");
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        var assessment = profile is null ? null : FitnessAssessmentScoring.FromProfile(profile);
        if (assessment is null)
            throw new AppException(400, "Hãy hoàn tất questionnaire trước khi tập Free.");
        // Applies to new starts only. Existing sessions/history are never rewritten.
        FitnessAssessmentScoring.EnsureAllowedLevel(assessment, plan.Difficulty);
        if (plan.IsPremium && (assessment.HasSafetyConcern || profile!.FitnessLevel != plan.Difficulty))
            throw new AppException(409, "Hồ sơ tập luyện đã thay đổi. Hãy xem lại và tạo đề xuất mới.");
        if (plan.Exercises.Count == 0 || plan.Exercises.Any(x => !x.Exercise.IsActive || x.Exercise.MuscleGroup != "Core"))
            throw new AppException(422, "Giáo trình cũ có bài không còn phù hợp. Hãy xác nhận lại mức tập để nhận giáo trình Core chuẩn.");

        var session = new WorkoutSession
        {
            Id = Guid.NewGuid(), UserId = userId, WorkoutPlanId = plan.Id,
            StartedAt = UtcNow, StartRequestId = request.RequestId, ScheduleDayId = request.ScheduleDayId,
            Status = WorkoutSessionStatus.InProgress,
            TotalExercises = plan.Exercises.Count,
            TotalSets = plan.Exercises.Sum(x => x.Sets)
        };
        foreach (var item in plan.Exercises.OrderBy(x => x.Order))
        {
            session.Exercises.Add(new WorkoutSessionExercise
            {
                Id = Guid.NewGuid(), WorkoutSessionId = session.Id, ExerciseId = item.ExerciseId,
                Order = item.Order, TargetSets = item.Sets,
                TargetReps = item.Reps, TargetDurationSeconds = item.DurationSeconds,
                RestSeconds = item.RestSeconds
            });
        }
        db.WorkoutSessions.Add(session);
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException) when (request.RequestId.HasValue || request.ScheduleDayId.HasValue)
        {
            var previous = await Query().SingleOrDefaultAsync(
                x => x.UserId == userId && ((request.RequestId.HasValue && x.StartRequestId == request.RequestId) ||
                    (request.ScheduleDayId.HasValue && x.ScheduleDayId == request.ScheduleDayId &&
                        x.Status != WorkoutSessionStatus.Cancelled)), ct);
            if (previous is null) throw;
            return previous.WorkoutPlanId == request.WorkoutPlanId && previous.ScheduleDayId == request.ScheduleDayId ? Map(previous)
                : throw new AppException(409, "Request ID is already associated with another workout.");
        }
        return await GetAsync(userId, session.Id, ct);
    }

    public async Task<WorkoutSessionResponse> GetAsync(Guid userId, Guid id, CancellationToken ct)
    {
        var session = await Query().SingleOrDefaultAsync(x => x.Id == id && x.UserId == userId, ct)
            ?? throw new AppException(404, "Workout session was not found.");
        return Map(session);
    }

    public async Task<WorkoutSessionResponse> UpdateExerciseAsync(
        Guid userId, Guid sessionId, Guid exerciseId, UpdateWorkoutExerciseRequest request, CancellationToken ct)
    {
        var session = await db.WorkoutSessions
            .Include(x => x.WorkoutPlan)
            .Include(x => x.Exercises).ThenInclude(x => x.Exercise)
            .SingleOrDefaultAsync(x => x.Id == sessionId && x.UserId == userId, ct)
            ?? throw new AppException(404, "Workout session was not found.");
        if (session.Status != WorkoutSessionStatus.InProgress)
            throw new AppException(409, "Only an in-progress workout can be updated.");
        if (session.ScheduleDayId.HasValue) await PremiumAccess.RequireAsync(db, userId, UtcNow, ct);
        var exercise = session.Exercises.SingleOrDefault(x => x.Id == exerciseId)
            ?? throw new AppException(404, "Session exercise was not found.");

        if (!ValidProgress(exercise, request.CompletedSets, request.CompletedReps,
            request.CompletedDurationSeconds, request.IsCompleted))
            throw new AppException(422, "Tiến độ buổi tập không khớp mục tiêu của bài.");
        if (exercise.CompletedSets == request.CompletedSets && exercise.CompletedReps == request.CompletedReps &&
            exercise.CompletedDurationSeconds == request.CompletedDurationSeconds && exercise.IsCompleted == request.IsCompleted)
            return Map(session);
        if (exercise.IsCompleted && ValidProgress(exercise, exercise.CompletedSets, exercise.CompletedReps,
            exercise.CompletedDurationSeconds, true))
            throw new AppException(409, "Bài tập đã hoàn thành.");
        session.Revision = Guid.NewGuid();
        exercise.CompletedSets = request.CompletedSets;
        exercise.CompletedReps = request.CompletedReps;
        exercise.CompletedDurationSeconds = request.CompletedDurationSeconds;
        exercise.IsCompleted = request.IsCompleted;
        RefreshTotals(session);
        await db.SaveChangesAsync(ct);
        return Map(session);
    }

    public async Task<WorkoutSessionResponse> CompleteAsync(Guid userId, Guid id, CancellationToken ct, int? activeTrainingSeconds = null)
    {
        var session = await EditableQuery(userId, id, ct);
        if (session.Status == WorkoutSessionStatus.Completed) return Map(session);
        if (session.Status != WorkoutSessionStatus.InProgress)
            throw new AppException(409, "Only an in-progress workout can be completed.");
        if (session.ScheduleDayId.HasValue) await PremiumAccess.RequireAsync(db, userId, UtcNow, ct);
        if (!HasAllExercises(session))
            throw new AppException(409, "Hãy hoàn thành đủ các bài trước khi kết thúc buổi tập.");
        var endedAt = UtcNow;
        var elapsed = (int)Math.Max(0, (endedAt - session.StartedAt).TotalSeconds);
        if (activeTrainingSeconds is int active && (active < 0 || active > elapsed ||
            active < session.Exercises.Sum(x => x.CompletedDurationSeconds)))
            throw new AppException(422, "Thời gian vận động không khớp thời gian buổi tập.");
        session.CompletedAt = endedAt;
        session.Status = WorkoutSessionStatus.Completed;
        session.DurationSeconds = elapsed;
        session.ActiveTrainingSeconds = activeTrainingSeconds;
        session.Revision = Guid.NewGuid();
        RefreshTotals(session);
        await db.SaveChangesAsync(ct);
        return Map(session);
    }

    public async Task<WorkoutSessionResponse> CancelAsync(Guid userId, Guid id, CancellationToken ct)
    {
        var session = await EditableQuery(userId, id, ct);
        if (session.Status == WorkoutSessionStatus.Cancelled) return Map(session);
        if (session.Status != WorkoutSessionStatus.InProgress)
            throw new AppException(409, "Only an in-progress workout can be cancelled.");
        session.Revision = Guid.NewGuid();
        session.Status = WorkoutSessionStatus.Cancelled;
        session.CompletedAt = UtcNow;
        session.DurationSeconds = (int)Math.Max(0, (session.CompletedAt.Value - session.StartedAt).TotalSeconds);
        RefreshTotals(session);
        await db.SaveChangesAsync(ct);
        return Map(session);
    }

    public async Task<IReadOnlyList<WorkoutHistoryResponse>> HistoryAsync(
        Guid userId, int page, int pageSize, CancellationToken ct)
    {
        page = Math.Max(page, 1);
        pageSize = Math.Clamp(pageSize, 1, 100);
        return await db.WorkoutSessions.AsNoTracking()
            .Where(x => x.UserId == userId && x.Status == WorkoutSessionStatus.Completed)
            .OrderByDescending(x => x.StartedAt).Skip((page - 1) * pageSize).Take(pageSize)
            .Select(x => new WorkoutHistoryResponse(x.Id, x.WorkoutPlan != null ? x.WorkoutPlan.Name : null,
                x.StartedAt, x.CompletedAt, x.DurationSeconds, x.CompletedExercises,
                x.TotalExercises, x.CompletedSets, x.TotalReps, x.ActiveTrainingSeconds))
            .ToListAsync(ct);
    }

    private async Task<WorkoutSession> EditableQuery(Guid userId, Guid id, CancellationToken ct) =>
        await db.WorkoutSessions.Include(x => x.WorkoutPlan)
            .Include(x => x.Exercises).ThenInclude(x => x.Exercise)
            .SingleOrDefaultAsync(x => x.Id == id && x.UserId == userId, ct)
            ?? throw new AppException(404, "Workout session was not found.");

    private IQueryable<WorkoutSession> Query() => db.WorkoutSessions.AsNoTracking()
        .Include(x => x.WorkoutPlan)
        .Include(x => x.Exercises.OrderBy(e => e.Order)).ThenInclude(x => x.Exercise);

    public static bool IsValidCompleted(WorkoutSession session) =>
        session.Status == WorkoutSessionStatus.Completed && session.CompletedAt.HasValue && HasAllExercises(session);

    private static bool HasAllExercises(WorkoutSession session) =>
        session.Exercises.Count > 0 && session.Exercises.Count == session.TotalExercises &&
        session.Exercises.All(x => x.IsCompleted &&
            ValidProgress(x, x.CompletedSets, x.CompletedReps, x.CompletedDurationSeconds, true));

    private static bool ValidProgress(WorkoutSessionExercise exercise, int sets, int reps, int duration, bool completed)
    {
        if (sets < 0 || sets > exercise.TargetSets || reps < 0 || duration < 0) return false;
        var repsPerSet = exercise.TargetReps.GetValueOrDefault();
        var secondsPerSet = exercise.TargetDurationSeconds.GetValueOrDefault();
        if ((repsPerSet > 0) == (secondsPerSet > 0) || exercise.TargetSets <= 0) return false;

        // Totals can include an unfinished set, but every reported finished set carries its full dose.
        var startedSets = Math.Min(sets + 1, exercise.TargetSets);
        if (reps < (long)sets * repsPerSet || reps > (long)startedSets * repsPerSet ||
            duration < (long)sets * secondsPerSet || duration > (long)startedSets * secondsPerSet) return false;
        return !completed || sets == exercise.TargetSets;
    }

    private static void RefreshTotals(WorkoutSession session)
    {
        session.CompletedExercises = session.Exercises.Count(x => x.IsCompleted);
        session.CompletedSets = session.Exercises.Sum(x => x.CompletedSets);
        session.TotalReps = session.Exercises.Sum(x => x.CompletedReps);
    }

    private static WorkoutSessionResponse Map(WorkoutSession session) => new(
        session.Id, session.WorkoutPlanId, session.WorkoutPlan?.Name,
        session.StartedAt, session.CompletedAt, session.Status, session.DurationSeconds,
        session.TotalExercises, session.CompletedExercises, session.TotalSets,
        session.CompletedSets, session.TotalReps,
        session.Exercises.OrderBy(x => x.Order).Select(x => new WorkoutSessionExerciseResponse(
            x.Id, x.Order, x.Exercise.ToResponse(), x.TargetSets, x.CompletedSets,
            x.TargetReps, x.CompletedReps, x.TargetDurationSeconds,
            x.CompletedDurationSeconds, x.RestSeconds, x.IsCompleted)).ToList(), session.ActiveTrainingSeconds);
}
