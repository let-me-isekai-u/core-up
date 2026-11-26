namespace CoreUp.Domain;

public enum RecoveryRating { Recovered, Partial, NotRecovered }
public enum ProposalDecision { Accept, Reject, Defer }
public enum ProposalState { Pending, Accepted, Rejected, Deferred }
public enum CoreDayKind { Workout, Rest, Recovery, Rescheduled }

public sealed class WeeklyCheckIn
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public DateTime RecordedAtUtc { get; set; }
    public DateOnly LocalDate { get; set; }
    public DateOnly WeekStart { get; set; }
    public string TimeZoneId { get; set; } = "";
    public string ConsentVersion { get; set; } = "";
    public string Source { get; set; } = "SelfReported";
    public decimal? HeightCm { get; set; }
    public decimal? WeightKg { get; set; }
    public decimal? TargetWeightKg { get; set; }
    public decimal? Bmi { get; set; }
    public decimal? WaistCm { get; set; }
    public int? SleepQuality { get; set; }
    public int? Fatigue { get; set; }
    public int? Rpe { get; set; }
    public RecoveryRating? Recovery { get; set; }
    public bool? PainOrLimitation { get; set; }
    public int? AvailabilityMask { get; set; }
    public string? Notes { get; set; }
}

public sealed class TrainingProposal
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public DateTime? DecidedAtUtc { get; set; }
    public DateTime? ProfileVersionUtc { get; set; }
    public Guid CheckInId { get; set; }
    public Guid? WorkoutPlanId { get; set; }
    public ProposalState State { get; set; }
    public string Snapshot { get; set; } = "";
    public Guid? BaseAcceptedProposalId { get; set; }
    public int EntitlementRevision { get; set; }
    public Guid? BaseRescheduleId { get; set; }
}

public sealed class CoreCalendarDay
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public Guid WorkoutPlanId { get; set; }
    public DateOnly LocalDate { get; set; }
    public string TimeZoneId { get; set; } = "";
    public DateTime CreatedAtUtc { get; set; }
    public CoreDayKind Kind { get; set; }
    public DateOnly? RescheduledTo { get; set; }
    public bool IsCurrent { get; set; } = true;
}


public sealed class CheckInReminder
{
    public Guid UserId { get; set; }
    public bool Enabled { get; set; }
    public DayOfWeek? DayOfWeek { get; set; }
    public TimeOnly? LocalTime { get; set; }
    public string? TimeZoneId { get; set; }
    public DateTime UpdatedAtUtc { get; set; }
}
