using System.Net;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Infrastructure.Premium;

namespace CoreUp.Tests;

public sealed class TingoSheetReviewTests
{
    private const string Sheet = "fixture_sheet";
    private const string Reference = "CUP0123456789ABCDEFABCD";

    [Fact]
    public async Task ReadOnlyBatchPreservesRowPositionsAndReportsOnlyUntrustedMatches()
    {
        var requests = new List<string>();
        using var http = new HttpClient(new SheetHandler(request =>
        {
            Assert.Equal(HttpMethod.Get, request.Method);
            Assert.Equal("sheets.googleapis.com", request.RequestUri!.Host);
            Assert.Equal("Bearer", request.Headers.Authorization!.Scheme);
            Assert.Equal("fixture-token", request.Headers.Authorization.Parameter);
            var url = Uri.UnescapeDataString(request.RequestUri.ToString());
            Assert.DoesNotContain(Reference, url);
            Assert.Contains("valueRenderOption=UNFORMATTED_VALUE", url);
            Assert.Contains("ranges='sheet''1'!A1:M1", url);
            requests.Add(url);
            return requests.Count == 1
                ? Json([
                    Headers(),
                    new { values = new object[][] { [], [10_000], [10_000.5], ["10000"] } },
                    new { values = new object[][] { ["X" + Reference], [], ["REF (" + Reference.ToLowerInvariant() + ")"], ["   "], [Reference] } }
                ])
                : Json([Headers(), new { }, new { }]);
        }));
        var reader = new TingoSheetReviewClient(http, _ => Task.FromResult("fixture-token"));

        var batch = await reader.ReadCandidatesAsync(Sheet, "sheet'1", 2, 100, Reference, default);
        var first = batch.Summary;
        Assert.Equal(new[] { 4, 6 }, batch.Candidates.Select(candidate => candidate.Row));
        Assert.All(batch.Candidates, candidate =>
        {
            Assert.Equal("Unverified", candidate.Status);
            Assert.Equal(Reference, candidate.Reference);
            Assert.Null(candidate.ObservedAmount);
        });
        Assert.Equal(new TingoSheetReviewPage(2, 101, 102, 5, 1, 3, 2), first);
        Assert.Equal("NeedsReview", first.Disposition);
        Assert.Contains("ranges='sheet''1'!C2:C101", requests[0]);
        Assert.Contains("ranges='sheet''1'!J2:J101", requests[0]);

        var second = await reader.ReadAsync(Sheet, "sheet'1", first.NextRow, 100, null, default);
        Assert.Equal(new TingoSheetReviewPage(102, 201, 202, 0, 0, 0, 0), second);
        Assert.Equal("NoCandidateInPage", second.Disposition);
        Assert.Contains("ranges='sheet''1'!J102:J201", requests[1]);
    }

    [Fact]
    public async Task UnavailableChangedOrMalformedSheetDoesNotReturnAPage()
    {
        var responses = new Queue<HttpResponseMessage>([
            new HttpResponseMessage(HttpStatusCode.Forbidden),
            Json([new { values = new[] { new[] { "changed" } } }, new { }, new { }]),
            Json([Headers(), new { values = new[] { "row-not-array" } }, new { }])
        ]);
        using var http = new HttpClient(new SheetHandler(_ => responses.Dequeue()));
        var reader = new TingoSheetReviewClient(http, _ => Task.FromResult("fixture-token"));
        foreach (var expected in new[] { 503, 422, 502 })
        {
            var error = await Assert.ThrowsAsync<AppException>(() =>
                reader.ReadAsync(Sheet, "sheet1", 2, 100, Reference, default));
            Assert.Equal(expected, error.StatusCode);
        }
    }

    [Fact]
    public async Task InvalidBoundsOrReferenceFailBeforeNetworkAccess()
    {
        using var http = new HttpClient(new SheetHandler(_ => throw new InvalidOperationException("Unexpected request")));
        var reader = new TingoSheetReviewClient(http, _ => throw new InvalidOperationException("Unexpected token request"));
        foreach (var (start, count, code) in new[] { (1, 20, Reference), (2, 201, Reference), (int.MaxValue, 2, Reference), (2, 20, Reference + "F") })
        {
            var error = await Assert.ThrowsAsync<AppException>(() =>
                reader.ReadAsync(Sheet, "sheet1", start, count, code, default));
            Assert.Equal(400, error.StatusCode);
        }
    }

    private static object Headers() =>
        new { values = new[] { Enumerable.Range(0, 13).Select(i => $"values_0_{i}").ToArray() } };

    private static HttpResponseMessage Json(object[] blocks) => new(HttpStatusCode.OK)
    {
        Content = new StringContent(JsonSerializer.Serialize(new { spreadsheetId = Sheet, valueRanges = blocks }))
    };

    private sealed class SheetHandler(Func<HttpRequestMessage, HttpResponseMessage> send) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(send(request));
    }
}
