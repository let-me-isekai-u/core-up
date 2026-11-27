using System.Globalization;
using System.Text;
using QRCoder;

namespace CoreUp.Infrastructure.Premium;

internal static class TpBankVietQr
{
    // VietQR account transfer uses NAPAS ID A000000727 and service QRIBFTTA.
    // The receiving bank resolves the account holder; Core-Up displays the configured name.
    public static byte[] Render(string accountNumber, long amount, string reference)
    {
        const string tpBankBin = "970423";
        var account = Field("00", tpBankBin) + Field("01", accountNumber);
        var transfer = Field("00", "A000000727") + Field("01", account) + Field("02", "QRIBFTTA");
        var payload = Field("00", "01") + Field("01", "12") + Field("38", transfer) +
            Field("53", "704") + Field("54", amount.ToString(CultureInfo.InvariantCulture)) + Field("58", "VN") +
            Field("62", Field("08", reference)) + "6304";
        return PngByteQRCodeHelper.GetQRCode(payload + CalculateCrc(payload), QRCodeGenerator.ECCLevel.M, 8);
    }

    private static string Field(string id, string value) =>
        id + Encoding.UTF8.GetByteCount(value).ToString("D2", CultureInfo.InvariantCulture) + value;

    private static string CalculateCrc(string payload)
    {
        const int polynomial = 0x1021;
        var crc = 0xffff;
        foreach (var value in Encoding.ASCII.GetBytes(payload))
        {
            crc ^= value << 8;
            for (var bit = 0; bit < 8; bit++)
                crc = ((crc & 0x8000) != 0 ? (crc << 1) ^ polynomial : crc << 1) & 0xffff;
        }
        return crc.ToString("X4", CultureInfo.InvariantCulture);
    }
}
