using System.Globalization;
using System.Net.Http.Headers;
using System.Text.Json;
using CoreUp.Application;
using Google.Apis.Auth.OAuth2;

namespace CoreUp.Infrastructure.Premium;

public sealed record TingoSheetReviewPage(int FirstRow, int LastRow, int NextRow, int PopulatedRows,
    int NumericAmountRows, int TextContentRows, int ReferenceMatches)
{
    public string Disposition => ReferenceMatches > 0 ? "NeedsReview" : "NoCandidateInPage";
}

public sealed record TingoSheetCandidate(int Row, string Reference, long? ObservedAmount)
{
    public string Status => "Unverified";
}

public sealed record TingoSheetReviewBatch(TingoSheetReviewPage Summary, IReadOnlyList<TingoSheetCandidate> Candidates);

// OAuth authenticates the reader. These observations cannot supply payment evidence.
public sealed class TingoSheetReviewClient(HttpClient http, Func<CancellationToken, Task<string>> getToken)
{
    public const int MaxPageRows = 200;
    private const string Scope = "https://www.googleapis.com/auth/spreadsheets.readonly";

    public static async Task<TingoSheetReviewClient> FromServiceAccountAsync(HttpClient http, string credentialPath,
        CancellationToken ct)
    {
        var account = await CredentialFactory.FromFileAsync<ServiceAccountCredential>(credentialPath, ct);
        var credential = account.ToGoogleCredential().CreateScoped(Scope);
        return new(http, token => credential.UnderlyingCredential.GetAccessTokenForRequestAsync(null, token));
    }

    public async Task<TingoSheetReviewPage> ReadAsync(string spreadsheetId, string sheetName, int firstRow,
        int rowCount, string? reference, CancellationToken ct) =>
        (await ReadCandidatesAsync(spreadsheetId, sheetName, firstRow, rowCount, reference, ct)).Summary;

    public async Task<TingoSheetReviewBatch> ReadCandidatesAsync(string spreadsheetId, string sheetName, int firstRow,
        int rowCount, string? reference, CancellationToken ct)
    {
        if (firstRow < 2 || rowCount is < 1 or > MaxPageRows || firstRow > int.MaxValue - rowCount ||
            reference is not null && !BankTransferReference.IsCompleteCode(reference))
            throw new AppException(400, "Phạm vi hàng hoặc mã CUP không hợp lệ.");
        if (spreadsheetId.Length is < 1 or > 128 ||
            spreadsheetId.Any(c => !char.IsAsciiLetterOrDigit(c) && c is not ('-' or '_')) ||
            string.IsNullOrWhiteSpace(sheetName) || sheetName.Length > 100 || sheetName.Any(char.IsControl))
            throw new AppException(400, "Cấu hình spreadsheet ID hoặc tên tab không hợp lệ.");

        var lastRow = firstRow + rowCount - 1;
        var tab = "'" + sheetName.Replace("'", "''", StringComparison.Ordinal) + "'!";
        var ranges = new[] { "A1:M1", Range("C"), Range("J") };
        var query = string.Join('&', ranges.Select(range => "ranges=" + Uri.EscapeDataString(tab + range)));
        var uri = $"https://sheets.googleapis.com/v4/spreadsheets/{spreadsheetId}/values:batchGet?majorDimension=ROWS&valueRenderOption=UNFORMATTED_VALUE&{query}";
        using var request = new HttpRequestMessage(HttpMethod.Get, uri);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", await getToken(ct));
        using var response = await http.SendAsync(request, ct);
        if (!response.IsSuccessStatusCode)
            throw new AppException(503, $"Google Sheets không trả được dữ liệu đọc (HTTP {(int)response.StatusCode}).");
        try
        {
            await using var body = await response.Content.ReadAsStreamAsync(ct);
            using var document = await JsonDocument.ParseAsync(body, cancellationToken: ct);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object ||
                !root.TryGetProperty("spreadsheetId", out var id) || id.ValueKind != JsonValueKind.String ||
                id.GetString() != spreadsheetId ||
                !root.TryGetProperty("valueRanges", out var blocks) || blocks.ValueKind != JsonValueKind.Array ||
                blocks.GetArrayLength() != 3)
                throw InvalidResponse();

            var header = Rows(blocks[0], 1);
            if (header.ValueKind == JsonValueKind.Undefined || header.GetArrayLength() != 1 ||
                header[0].GetArrayLength() != 13 ||
                Enumerable.Range(0, 13).Any(i => header[0][i].ValueKind != JsonValueKind.String ||
                    header[0][i].GetString() != $"values_0_{i}"))
                throw new AppException(422, "Header Sheet đã đổi. Cần xác minh lại cấu trúc trước khi đọc đối soát.");

            var amounts = Rows(blocks[1], rowCount);
            var contents = Rows(blocks[2], rowCount);
            int populated = 0, numeric = 0, text = 0;
            var candidates = new List<TingoSheetCandidate>();
            for (var index = 0; index < rowCount; index++)
            {
                var amount = Cell(amounts, index);
                var content = Cell(contents, index);
                if (HasValue(amount) || HasValue(content)) populated++;
                var observedAmount = ParseAmount(amount);
                if (observedAmount.HasValue) numeric++;
                if (content.ValueKind != JsonValueKind.String || string.IsNullOrWhiteSpace(content.GetString())) continue;
                text++;
                if (reference is not null && BankTransferReference.InContent().Matches(content.GetString()!)
                    .Any(match => string.Equals(match.Value, reference, StringComparison.OrdinalIgnoreCase)))
                    candidates.Add(new(firstRow + index, reference, observedAmount));
            }
            return new(new(firstRow, lastRow, lastRow + 1, populated, numeric, text, candidates.Count), candidates);
        }
        catch (JsonException)
        {
            throw InvalidResponse();
        }

        string Range(string column) => string.Create(CultureInfo.InvariantCulture, $"{column}{firstRow}:{column}{lastRow}");
    }

    private static JsonElement Rows(JsonElement block, int maxRows)
    {
        if (block.ValueKind != JsonValueKind.Object) throw InvalidResponse();
        if (!block.TryGetProperty("values", out var rows)) return default;
        if (rows.ValueKind != JsonValueKind.Array || rows.GetArrayLength() > maxRows ||
            rows.EnumerateArray().Any(row => row.ValueKind != JsonValueKind.Array))
            throw InvalidResponse();
        return rows;
    }

    private static JsonElement Cell(JsonElement rows, int index) =>
        rows.ValueKind == JsonValueKind.Array && index < rows.GetArrayLength() && rows[index].GetArrayLength() > 0
            ? rows[index][0] : default;

    private static long? ParseAmount(JsonElement cell) =>
        cell.ValueKind == JsonValueKind.Number && cell.TryGetDecimal(out var value) &&
        value is > 0 and <= long.MaxValue && decimal.Truncate(value) == value ? (long)value : null;

    private static bool HasValue(JsonElement cell) =>
        cell.ValueKind is not (JsonValueKind.Undefined or JsonValueKind.Null) &&
        (cell.ValueKind != JsonValueKind.String || !string.IsNullOrWhiteSpace(cell.GetString()));

    private static AppException InvalidResponse() => new(502, "Google Sheets trả cấu trúc dữ liệu không hợp lệ.");
}
