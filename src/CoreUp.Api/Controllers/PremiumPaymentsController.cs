using CoreUp.Infrastructure.Premium;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace CoreUp.Api.Controllers;

[Authorize]
[Route("api/premium/payments")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class PremiumPaymentsController(PremiumPaymentService payments) : ApiControllerBase
{
    [HttpGet("offer")]
    public async Task<ActionResult<PaymentOfferResponse>> Offer(CancellationToken ct) =>
        Ok(await payments.GetOfferAsync(CurrentUserId, ct));

    [HttpPost("orders")]
    public async Task<ActionResult<PaymentOrderResponse>> Create(CancellationToken ct) =>
        StatusCode(201, await payments.CreateAsync(CurrentUserId, ct));

    [HttpGet("orders/{id:guid}")]
    public async Task<ActionResult<PaymentOrderResponse>> Get(Guid id, CancellationToken ct) =>
        Ok(await payments.GetAsync(CurrentUserId, id, ct));

    [HttpGet("orders/{id:guid}/qr")]
    public async Task<IActionResult> Qr(Guid id, CancellationToken ct) =>
        File(await payments.GetQrAsync(CurrentUserId, id, ct), "image/png");

    [HttpPost("orders/{id:guid}/cancel")]
    public async Task<ActionResult<PaymentOrderResponse>> Cancel(Guid id, CancellationToken ct) =>
        Ok(await payments.CancelAsync(CurrentUserId, id, ct));

    [HttpPost("orders/{id:guid}/reconcile")]
    public async Task<ActionResult<PaymentOrderResponse>> Reconcile(Guid id, CancellationToken ct) =>
        Ok(await payments.ReconcileAsync(CurrentUserId, id, ct));

    [AllowAnonymous]
    [HttpPost("sandbox/webhook")]
    [RequestSizeLimit(8192)]
    public async Task<IActionResult> Webhook(CancellationToken ct)
    {
        using var body = new MemoryStream();
        await Request.Body.CopyToAsync(body, ct);
        await payments.ReceiveAsync(body.ToArray(), Request.Headers["X-CoreUp-Timestamp"].FirstOrDefault(),
            Request.Headers["X-CoreUp-Signature"].FirstOrDefault(), ct);
        return Ok(new { received = true });
    }
}
