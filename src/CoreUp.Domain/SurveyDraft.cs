namespace CoreUp.Domain;

public enum SurveySection { Training, Nutrition, Assessment }
public enum SurveyConsent { Granted, Declined }

public sealed class SurveyDraft
{
    public Guid UserId { get; set; }
    public SurveySection Section { get; set; }
    public Guid Revision { get; set; }
    public string? ConsentVersion { get; set; }
    public SurveyConsent? Consent { get; set; }
    public DateTime UpdatedAtUtc { get; set; }
    public string Inputs { get; set; } = "{}";
}
