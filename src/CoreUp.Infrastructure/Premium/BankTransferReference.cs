using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace CoreUp.Infrastructure.Premium;

internal static partial class BankTransferReference
{
    [GeneratedRegex(@"(?<![\p{L}\p{N}])CUP[0-9A-F]{20}(?![\p{L}\p{N}])",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    public static partial Regex InContent();

    public static string Create() => "CUP" + Convert.ToHexString(RandomNumberGenerator.GetBytes(10));

    public static bool IsCompleteCode(string value)
    {
        var match = InContent().Match(value);
        return match.Success && match.Length == value.Length;
    }
}
