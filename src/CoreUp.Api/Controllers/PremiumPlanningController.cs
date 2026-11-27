using CoreUp.Application;
using CoreUp.Infrastructure.Premium;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace CoreUp.Api.Controllers;

[Authorize]
[Route("api/premium")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class PremiumPlanningController(WeeklyCheckInService checkIns, TrainingRecommendationService training,
    RecoveryScheduleService calendar, NutritionGuidanceService nutrition) : ApiControllerBase
{
    [HttpPost("check-ins")]
    public async Task<ActionResult<WeeklyCheckInResponse>> CreateCheckIn(WeeklyCheckInRequest request, CancellationToken ct) =>
        StatusCode(201, await checkIns.CreateAsync(CurrentUserId, request, ct));

    [HttpGet("check-ins")]
    public async Task<ActionResult<IReadOnlyList<WeeklyCheckInResponse>>> CheckIns(CancellationToken ct) =>
        Ok(await checkIns.ListAsync(CurrentUserId, ct));

    [HttpPut("check-ins/{id:guid}/complete-recovery")]
    public async Task<ActionResult<WeeklyCheckInResponse>> CompleteRecovery(Guid id, CompleteCheckInRecoveryRequest request, CancellationToken ct) =>
        Ok(await checkIns.CompleteRecoveryAsync(CurrentUserId, id, request, ct));

    [HttpGet("check-ins/reminder")]
    public async Task<ActionResult<CheckInReminderResponse>> GetReminder(CancellationToken ct) =>
        Ok(await checkIns.GetReminderAsync(CurrentUserId, ct));

    [HttpPut("check-ins/reminder")]
    public async Task<ActionResult<CheckInReminderResponse>> SetReminder(CheckInReminderRequest request, CancellationToken ct) =>
        Ok(await checkIns.SetReminderAsync(CurrentUserId, request, ct));

    [HttpPost("training/proposals")]
    public async Task<ActionResult<TrainingProposalResponse>> CreateProposal(TrainingProposalRequest request, CancellationToken ct) =>
        Ok(await training.CreateAsync(CurrentUserId, request, ct));

    [HttpGet("training/proposals/{id:guid}")]
    public async Task<ActionResult<TrainingProposalResponse>> GetProposal(Guid id, CancellationToken ct) =>
        Ok(await training.GetAsync(CurrentUserId, id, ct));

    [HttpGet("training/proposals/resumable")]
    public async Task<ActionResult<ResumableTrainingProposal>> ResumableProposal(CancellationToken ct) =>
        Ok(await training.GetResumableAsync(CurrentUserId, ct));

    [HttpPost("training/proposals/{id:guid}/decision")]
    public async Task<ActionResult<TrainingProposalResponse>> Decide(Guid id, DecideProposalRequest request, CancellationToken ct) =>
        Ok(await training.DecideAsync(CurrentUserId, id, request.Decision, ct));

    [HttpGet("calendar")]
    public async Task<ActionResult<CalendarResponse>> Calendar([FromQuery] string? timeZoneId, [FromQuery] CalendarPeriod period,
        [FromQuery] DateOnly? date, CancellationToken ct) =>
        Ok(await calendar.GetAsync(CurrentUserId, timeZoneId, period, date, ct));

    [HttpGet("calendar/coach-today")]
    public async Task<ActionResult<CoachScheduleResponse>> CoachToday([FromQuery] string? timeZoneId, CancellationToken ct) =>
        Ok(await calendar.GetCoachTodayAsync(CurrentUserId, timeZoneId, ct));

    [HttpPost("calendar/days/{id:guid}/reschedule")]
    public async Task<IActionResult> Reschedule(Guid id, RescheduleRequest request, CancellationToken ct)
    {
        await calendar.RescheduleAsync(CurrentUserId, id, request, ct);
        return NoContent();
    }

    [HttpPost("nutrition/guidance")]
    public async Task<ActionResult<NutritionGuidanceResponse>> Nutrition(NutritionGuidanceRequest request, CancellationToken ct) =>
        Ok(await nutrition.GetAsync(CurrentUserId, request, ct));
}
