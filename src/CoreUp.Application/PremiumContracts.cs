using System.ComponentModel.DataAnnotations;
using CoreUp.Domain;

namespace CoreUp.Application;

public sealed class WeeklyCheckInRequest
{
    [Required, StringLength(100)] public string TimeZoneId { get; init; } = "";
    [Required, StringLength(24)] public string ConsentVersion { get; init; } = "";
    [Range(100, 250)] public decimal? HeightCm { get; init; }
    [Range(30, 300)] public decimal? WeightKg { get; init; }
    [Range(30, 300)] public decimal? TargetWeightKg { get; init; }
    [Range(40, 250)] public decimal? WaistCm { get; init; }
    [Range(1, 5)] public int? SleepQuality { get; init; }
    [Range(1, 5)] public int? Fatigue { get; init; }
    [Range(0, 10)] public int? Rpe { get; init; }
    public RecoveryRating? Recovery { get; init; }
    public bool? PainOrLimitation { get; init; }
    public DayOfWeek[]? AvailableWeekdays { get; init; }
    [StringLength(500)] public string? Notes { get; init; }
}

public sealed record WeeklyCheckInResponse(
    Guid Id, DateTime RecordedAtUtc, DateOnly LocalDate, DateOnly WeekStart,
    string TimeZoneId, string ConsentVersion, string Source,
    decimal? HeightCm, decimal? WeightKg, decimal? TargetWeightKg, decimal? Bmi,
    decimal? WaistCm, int? SleepQuality, int? Fatigue, int? Rpe, RecoveryRating? Recovery,
    bool? PainOrLimitation, DayOfWeek[]? AvailableWeekdays, string? Notes);

public sealed record CheckInReminderRequest(bool? Enabled, DayOfWeek? DayOfWeek, TimeOnly? LocalTime, string? TimeZoneId);
public sealed record CheckInReminderResponse(bool Enabled, DayOfWeek? DayOfWeek, TimeOnly? LocalTime, string? TimeZoneId, DateTime? UpdatedAtUtc);
public sealed record CompleteCheckInRecoveryRequest(RecoveryRating? Recovery, bool? PainOrLimitation);

public sealed class TrainingProposalRequest
{
    [Required, StringLength(100)] public string TimeZoneId { get; init; } = "";
    [Required, StringLength(24)] public string ConsentVersion { get; init; } = "";
    public FitnessGoal? Goal { get; init; }
    [Range(10, 180)] public int PreferredMinutes { get; init; }
    public DayOfWeek[]? AvailableWeekdays { get; init; }
}

public sealed record DecideProposalRequest(ProposalDecision? Decision);
public sealed record ProposalExercise(Guid ExerciseId, string Slug, string Name, int Order,
    int Sets, int? Reps, int? DurationSeconds, int RestSeconds);
public sealed record ProposalDay(DateOnly LocalDate, CoreDayKind Kind);
public sealed record TrainingPreview(string TimeZoneId, FitnessLevel Level, FitnessGoal Goal,
    int EstimatedMinutes, IReadOnlyList<ProposalExercise> Exercises, IReadOnlyList<ProposalDay> Days,
    string RuleVersion, string CatalogVersion, string ConsentVersion, DateTime ConsentAtUtc,
    DateTime AssessmentAtUtc, DateTime CheckInAtUtc, DateTime? LastWorkoutAtUtc,
    int RecentValidSessions, IReadOnlyList<string> Reasons, IReadOnlyList<string> Warnings,
    IReadOnlyList<string> EvidenceReferences);
public sealed record TrainingProposalResponse(string Status, Guid? Id, ProposalState? State,
    DateTime? CreatedAtUtc, DateTime? DecidedAtUtc, Guid? WorkoutPlanId, TrainingPreview? Preview,
    IReadOnlyList<string> MissingInputs, IReadOnlyList<string> Warnings);
public sealed record ResumableTrainingProposal(string Status, TrainingProposalResponse? Proposal);

public enum CalendarPeriod { Day, Week, Month }
public enum ScheduleStatus { Workout, Rest, Recovery, Completed, Missed, Rescheduled, Unplanned }
public sealed record CalendarDayResponse(DateOnly LocalDate, string TimeZoneId, ScheduleStatus Status,
    Guid? ScheduleDayId, Guid? WorkoutPlanId, Guid? CompletedSessionId, DateOnly? RescheduledTo,
    int ActualCompletedSessions);
public sealed record CalendarResponse(string TimeZoneId, DateOnly Today, DateOnly From, DateOnly Through,
    IReadOnlyList<CalendarDayResponse> Days, int Planned, int ScheduledCompleted, int Remaining,
    int ActualCompleted, int ScheduledSessionStreak, IReadOnlyList<CalendarCheckInPoint> CheckIns, string Review);
public sealed record CalendarCheckInPoint(Guid CheckInId, DateOnly LocalDate, string TimeZoneId,
    DateTime RecordedAtUtc, decimal? WeightKg, decimal? WaistCm);
public sealed record CoachScheduleResponse(string Status, string TimeZoneId, DateOnly Today,
    DateOnly? StartsOn, DateOnly? EndsOn, string? PlanName, CalendarDayResponse? Day, bool ExtraWorkoutAllowed);
public sealed record RescheduleRequest(DateOnly LocalDate);

public static class CoreLocalCalendar
{
    public static TimeZoneInfo Zone(string? id)
    {
        if (id is null || id.Length > 100 || (id != "UTC" &&
            (!id.Contains('/') || !TimeZoneInfo.TryConvertIanaIdToWindowsId(id, out _))) ||
            !TimeZoneInfo.TryFindSystemTimeZoneById(id, out var zone))
            throw new AppException(400, "Cần múi giờ IANA hợp lệ từ thiết bị.");
        return zone;
    }

    public static DateOnly LocalDate(DateTime utc, TimeZoneInfo zone) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(utc, zone));

    public static DateOnly WeekStart(DateOnly date) => date.AddDays(-(((int)date.DayOfWeek + 6) % 7));

    public static DayOfWeek[] Weekdays(int mask) =>
        Enum.GetValues<DayOfWeek>().Where(day => (mask & (1 << (int)day)) != 0).ToArray();

    public static int Mask(DayOfWeek[] days)
    {
        if (days.Length is < 1 or > 7 || days.Any(day => !Enum.IsDefined(day)) ||
            days.Distinct().Count() != days.Length)
            throw new AppException(400, "Chọn từ một đến bảy ngày khác nhau trong tuần.");
        return days.Aggregate(0, (mask, day) => mask | (1 << (int)day));
    }

    public static bool ViolatesRollingRest(IEnumerable<DateOnly> dates)
    {
        var occupied = dates.ToHashSet();
        return occupied.Any(date => Enumerable.Range(1, 6).All(offset => occupied.Contains(date.AddDays(offset))));
    }
}
