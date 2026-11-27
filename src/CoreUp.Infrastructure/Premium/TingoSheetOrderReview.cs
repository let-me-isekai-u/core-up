using System.Text.Json;
using CoreUp.Application;
using Microsoft.Extensions.Options;

namespace CoreUp.Infrastructure.Premium;

public sealed class TingoSheetOptions
{
    public bool EnableOrderReview { get; set; }
    public string? SpreadsheetId { get; set; }
    public string? ServiceAccountFile { get; set; }
    public string SheetName { get; set; } = "sheet1";
    public int ReviewFirstRow { get; set; } = 2;
    public int ReviewRowCount { get; set; } = 100;
}

// This interface can flag an order for review; it has no way to issue a verified payment.
public interface ITingoSheetOrderReview
{
    bool Enabled { get; }
    Task<IReadOnlyList<TingoSheetCandidate>> FindCandidatesAsync(string reference, CancellationToken ct);
}

public sealed class TingoSheetOrderReview(HttpClient http, IOptions<TingoSheetOptions> options) : ITingoSheetOrderReview
{
    public bool Enabled => options.Value.EnableOrderReview;

    public async Task<IReadOnlyList<TingoSheetCandidate>> FindCandidatesAsync(string reference, CancellationToken ct)
    {
        var settings = options.Value;
        if (!Enabled || string.IsNullOrWhiteSpace(settings.SpreadsheetId) ||
            string.IsNullOrWhiteSpace(settings.ServiceAccountFile) || !Path.IsPathFullyQualified(settings.ServiceAccountFile))
            throw new AppException(503, "Đối soát Sheet chưa có cấu hình chỉ đọc.");
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(15));
        try
        {
            var client = await TingoSheetReviewClient.FromServiceAccountAsync(http, settings.ServiceAccountFile, deadline.Token);
            var result = await client.ReadCandidatesAsync(settings.SpreadsheetId, settings.SheetName,
                settings.ReviewFirstRow, settings.ReviewRowCount, reference, deadline.Token);
            return result.Candidates;
        }
        catch (Exception error) when (!ct.IsCancellationRequested &&
            (error is IOException or ArgumentException or InvalidOperationException or JsonException or
                UnauthorizedAccessException or HttpRequestException or OperationCanceledException or
                Google.Apis.Auth.OAuth2.Responses.TokenResponseException or System.Security.Cryptography.CryptographicException ||
                error is AppException { StatusCode: 400 or 422 or 502 }))
        {
            throw new AppException(503, "Đối soát Sheet tạm thời không khả dụng. Đơn giữ nguyên trạng thái.");
        }
    }
}
