using System.ComponentModel.DataAnnotations;
using CoreUp.Domain;

namespace CoreUp.Infrastructure.Premium;

public sealed class AssessmentSurveyInputs
{
    public int QuestionnaireVersion { get; init; }
    [MaxLength(7)] public int?[]? Answers { get; init; }
    public FitnessLevel? UserSelectedLevel { get; init; }
    public bool ConfirmHigherLevel { get; init; }
}

public sealed class TrainingSurveyInputs
{
    [Range(10, 180)] public int? PreferredMinutes { get; init; }
    public FitnessGoal? Goal { get; init; }
    [MaxLength(7)] public DayOfWeek[]? AvailableWeekdays { get; init; }
}

public sealed class NutritionSurveyInputs
{
    public NutritionScreening? Screening { get; init; }
    public EquationBranch? EquationBranch { get; init; }
    public NutritionActivity? ActivityBeyondCore { get; init; }
    public FoodPreference? Preference { get; init; }
    public FitnessGoal? Goal { get; init; }
    [Range(18, 120)] public int? AgeYears { get; init; }
    [Range(100, 250)] public decimal? HeightCm { get; init; }
    [Range(30, 300)] public decimal? WeightKg { get; init; }
    [MaxLength(12)] public string[]? AvoidedFoods { get; init; }
    public bool IncludeFoodBasket { get; init; }
}

public sealed record SaveSurveyStep<T>(Guid? Revision, SurveyConsent? Consent,
    [StringLength(24)] string? ConsentVersion, [Required] T Inputs,
    bool ConfirmCurrentMeasurements = false);
public sealed record SurveyStep<T>(Guid Revision, SurveyConsent? Consent, string? ConsentVersion, DateTime UpdatedAtUtc, T Inputs);
public sealed record SurveySectionReadiness(string Status, IReadOnlyList<string> MissingFields, bool NeedsConsent,
    string NextAction, IReadOnlyList<string> Warnings);
public sealed record SurveyMeasurements(DateOnly? DateOfBirth, decimal? HeightCm, decimal? WeightKg);
public sealed record SurveyReadinessResponse(string Tier, string SurveyStatus, bool SurveyIncomplete, string NextAction,
    bool StandardWorkoutAvailable, bool TrainingPlanReady, bool NutritionReady, bool ReeReady, bool NeedsConsent,
    bool ScheduledPlanNeedsReview,
    IReadOnlyList<string> MissingSections, IReadOnlyList<string> MissingFields,
    SurveySectionReadiness Assessment, SurveySectionReadiness Training, SurveySectionReadiness Nutrition,
    FoodBasketStatus? FoodBasketStatus, IReadOnlyList<string> ReeMissingFields, SurveyMeasurements ExistingMeasurements,
    SurveyStep<AssessmentSurveyInputs>? AssessmentDraft, SurveyStep<TrainingSurveyInputs>? TrainingDraft,
    SurveyStep<NutritionSurveyInputs>? NutritionDraft);
