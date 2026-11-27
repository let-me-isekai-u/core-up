using CoreUp.Application;
using CoreUp.Infrastructure.Premium;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace CoreUp.Api.Controllers;

[Authorize]
[Route("api/profile")]
public sealed class ProfileController(ProfileService profiles, SurveyReadinessService readiness) : ApiControllerBase
{
    [HttpGet("readiness")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<ActionResult<SurveyReadinessResponse>> Readiness([FromQuery] string? timeZoneId, CancellationToken ct) =>
        Ok(await readiness.GetAsync(CurrentUserId, timeZoneId, ct));

    [HttpPut("readiness/assessment")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<ActionResult<SurveyStep<AssessmentSurveyInputs>>> SaveAssessment(SaveSurveyStep<AssessmentSurveyInputs> request, CancellationToken ct) =>
        Ok(await readiness.SaveAssessmentAsync(CurrentUserId, request, ct));

    [HttpPut("readiness/training")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<ActionResult<SurveyStep<TrainingSurveyInputs>>> SaveTraining(SaveSurveyStep<TrainingSurveyInputs> request, CancellationToken ct) =>
        Ok(await readiness.SaveTrainingAsync(CurrentUserId, request, ct));

    [HttpPut("readiness/nutrition")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<ActionResult<SurveyStep<NutritionSurveyInputs>>> SaveNutrition(SaveSurveyStep<NutritionSurveyInputs> request, CancellationToken ct) =>
        Ok(await readiness.SaveNutritionAsync(CurrentUserId, request, ct));

    [HttpGet]
    public async Task<ActionResult<ProfileResponse>> Get(CancellationToken ct) =>
        Ok(await profiles.GetAsync(CurrentUserId, ct));

    [HttpPost("fitness-assessment/preview")]
    public ActionResult<FitnessAssessmentResponse> Preview(FitnessAssessmentPreviewRequest request) =>
        Ok(FitnessAssessmentScoring.Evaluate(request.Answers));

    [HttpPost("fitness-assessment")]
    public async Task<ActionResult<ProfileResponse>> Assess(FitnessAssessmentRequest request, CancellationToken ct) =>
        Ok(await profiles.AssessAsync(CurrentUserId, request, ct));

    [HttpPut("measurements")]
    public async Task<ActionResult<ProfileResponse>> Measurements(MeasurementsRequest request, CancellationToken ct) =>
        Ok(await profiles.UpdateMeasurementsAsync(CurrentUserId, request, ct));

    [HttpPost]
    public async Task<ActionResult<ProfileResponse>> Create(ProfileRequest request, CancellationToken ct)
    {
        var result = await profiles.CreateAsync(CurrentUserId, request, ct);
        return CreatedAtAction(nameof(Get), result);
    }

    [HttpPut]
    public async Task<ActionResult<ProfileResponse>> Update(ProfileRequest request, CancellationToken ct) =>
        Ok(await profiles.UpdateAsync(CurrentUserId, request, ct));
}
