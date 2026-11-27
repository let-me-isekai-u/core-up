using System.Globalization;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Infrastructure.Premium;

namespace CoreUp.Api;

internal static class TingoSheetAuditCommand
{
    public static async Task<int> RunAsync(IConfiguration configuration, string[] args)
    {
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(30));
        try
        {
            if (args.Length is not (0 or 2 or 3))
                throw new AppException(400, "Cách dùng: --audit-tingo-sheet [hàng-bắt-đầu số-hàng [mã-CUP]].");
            var firstRow = args.Length == 0 ? 2 : ParseNumber(args[0]);
            var count = args.Length == 0 ? 100 : ParseNumber(args[1]);
            var spreadsheetId = configuration["TingoSheet:SpreadsheetId"];
            var credentials = configuration["TingoSheet:ServiceAccountFile"];
            if (string.IsNullOrWhiteSpace(spreadsheetId) ||
                string.IsNullOrWhiteSpace(credentials) || !Path.IsPathFullyQualified(credentials))
                throw new AppException(503, "Cần TingoSheet__SpreadsheetId và đường dẫn tuyệt đối TingoSheet__ServiceAccountFile.");

            using var http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false })
            {
                Timeout = TimeSpan.FromSeconds(15),
                MaxResponseContentBufferSize = 1_048_576
            };
            var reader = await TingoSheetReviewClient.FromServiceAccountAsync(http, credentials, deadline.Token);
            var report = await reader.ReadAsync(spreadsheetId, configuration["TingoSheet:SheetName"] ?? "sheet1",
                firstRow, count, args.Length == 3 ? args[2] : null, deadline.Token);
            Console.WriteLine(JsonSerializer.Serialize(report, new JsonSerializerOptions(JsonSerializerDefaults.Web)));
            return 0;
        }
        catch (AppException error)
        {
            Console.Error.WriteLine(error.Message);
            return 1;
        }
        catch (Exception error) when (error is IOException or ArgumentException or InvalidOperationException or
            JsonException or UnauthorizedAccessException or HttpRequestException or OperationCanceledException or
            Google.Apis.Auth.OAuth2.Responses.TokenResponseException or System.Security.Cryptography.CryptographicException)
        {
            Console.Error.WriteLine("Không đọc được Sheet qua xác thực chỉ đọc. Kiểm tra credential, quyền Viewer và kết nối.");
            return 1;
        }
    }

    private static int ParseNumber(string value) =>
        int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var number)
            ? number : throw new AppException(400, "Số hàng phải là số nguyên.");
}
