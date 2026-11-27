using System.ComponentModel.DataAnnotations;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace CoreUp.Infrastructure.Premium;

public sealed class WeeklyCheckInService(CoreUpDbContext db, TimeProvider clock)
{
    public const string ConsentVersion = "health-check-in-v1";

    public async Task<WeeklyCheckInResponse> CreateAsync(Guid userId, WeeklyCheckInRequest request, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await PremiumAccess.RequireAsync(db, userId, now, ct);
        var zone = CoreLocalCalendar.Zone(request.TimeZoneId);
        if (!Validator.TryValidateObject(request, new(request), null, true) ||
            request.ConsentVersion != ConsentVersion ||
            (request.Recovery.HasValue && !Enum.IsDefined(request.Recovery.Value)))
            throw new AppException(400, "Cần dữ liệu check-in hợp lệ và đồng ý chia sẻ cho check-in.");
        if (request.HeightCm is null && request.WeightKg is null && request.TargetWeightKg is null &&
            request.WaistCm is null && request.SleepQuality is null && request.Fatigue is null &&
            request.Rpe is null && request.Recovery is null && request.PainOrLimitation is null &&
            request.AvailableWeekdays is null && string.IsNullOrWhiteSpace(request.Notes))
            throw new AppException(400, "Có thể bỏ qua check-in hoặc nhập ít nhất một thông tin.");
        var date = CoreLocalCalendar.LocalDate(now, zone);
        var week = CoreLocalCalendar.WeekStart(date);
        if (await db.WeeklyCheckIns.AnyAsync(x => x.UserId == userId && x.WeekStart == week, ct))
            throw new AppException(409, "Bạn đã check-in tuần này.");
        var record = new WeeklyCheckIn
        {
            Id = Guid.NewGuid(), UserId = userId, RecordedAtUtc = now, LocalDate = date, WeekStart = week,
            TimeZoneId = zone.Id, ConsentVersion = ConsentVersion,
            HeightCm = request.HeightCm, WeightKg = request.WeightKg,
            TargetWeightKg = request.TargetWeightKg, WaistCm = request.WaistCm,
            SleepQuality = request.SleepQuality, Fatigue = request.Fatigue, Rpe = request.Rpe, Recovery = request.Recovery,
            PainOrLimitation = request.PainOrLimitation, Notes = request.Notes?.Trim(),
            AvailabilityMask = request.AvailableWeekdays is null ? null : CoreLocalCalendar.Mask(request.AvailableWeekdays)
        };
        if (record.HeightCm is decimal height && record.WeightKg is decimal weight)
            record.Bmi = BmiCalculator.Calculate(height, weight);
        db.WeeklyCheckIns.Add(record);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            throw new AppException(409, "Bạn đã check-in tuần này.");
        }
        return Map(record);
    }

    public async Task<IReadOnlyList<WeeklyCheckInResponse>> ListAsync(Guid userId, CancellationToken ct)
    {
        await PremiumAccess.RequireAsync(db, userId, clock.GetUtcNow().UtcDateTime, ct);
        return (await db.WeeklyCheckIns.AsNoTracking().Where(x => x.UserId == userId)
            .OrderByDescending(x => x.RecordedAtUtc).Take(52).ToListAsync(ct)).Select(Map).ToArray();
    }

    public async Task<WeeklyCheckInResponse> CompleteRecoveryAsync(Guid userId, Guid id, CompleteCheckInRecoveryRequest request, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await PremiumAccess.RequireAsync(db, userId, now, ct);
        if (request.Recovery is not RecoveryRating recovery || !Enum.IsDefined(recovery) || request.PainOrLimitation is not bool pain)
            throw new AppException(400, "Cần xác nhận phục hồi và tình trạng đau hoặc hạn chế.");
        var owned = db.WeeklyCheckIns.AsNoTracking().Where(x => x.UserId == userId && x.Id == id);
        var row = await owned.SingleOrDefaultAsync(ct) ?? throw new AppException(404, "Không tìm thấy check-in.");
        if (row.Recovery == recovery && row.PainOrLimitation == pain) return Map(row);
        var zone = CoreLocalCalendar.Zone(row.TimeZoneId);
        if (row.WeekStart != CoreLocalCalendar.WeekStart(CoreLocalCalendar.LocalDate(now, zone)))
            throw new AppException(409, "Chỉ có thể bổ sung câu trả lời còn trống của tuần hiện tại.");
        await owned.Where(x => (x.Recovery == null || x.Recovery == recovery) &&
            (x.PainOrLimitation == null || x.PainOrLimitation == pain))
            .ExecuteUpdateAsync(update => update.SetProperty(x => x.Recovery, recovery).SetProperty(x => x.PainOrLimitation, pain), ct);
        row = await owned.SingleAsync(ct);
        if (row.Recovery != recovery || row.PainOrLimitation != pain)
            throw new AppException(409, "Check-in đã có câu trả lời. Hãy tải lại.");
        return Map(row);
    }

    public async Task<CheckInReminderResponse> GetReminderAsync(Guid userId, CancellationToken ct)
    {
        await PremiumAccess.RequireAsync(db, userId, clock.GetUtcNow().UtcDateTime, ct);
        return MapReminder(await db.CheckInReminders.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct));
    }

    public async Task<CheckInReminderResponse> SetReminderAsync(Guid userId, CheckInReminderRequest request, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await PremiumAccess.RequireAsync(db, userId, now, ct);
        if (request.Enabled is null || (request.Enabled == true &&
            (request.DayOfWeek is not DayOfWeek day || !Enum.IsDefined(day) || request.LocalTime is null)))
            throw new AppException(400, "Khi bật nhắc, cần ngày trong tuần, giờ địa phương và múi giờ.");
        var zone = request.Enabled == true ? CoreLocalCalendar.Zone(request.TimeZoneId) : null;
        var row = await db.CheckInReminders.SingleOrDefaultAsync(x => x.UserId == userId, ct);
        if (row is null)
        {
            row = new() { UserId = userId };
            db.CheckInReminders.Add(row);
        }
        row.Enabled = request.Enabled.Value;
        row.DayOfWeek = row.Enabled ? request.DayOfWeek : null;
        row.LocalTime = row.Enabled ? request.LocalTime : null;
        row.TimeZoneId = zone?.Id;
        row.UpdatedAtUtc = now;
        await db.SaveChangesAsync(ct);
        return MapReminder(row);
    }

    private static CheckInReminderResponse MapReminder(CheckInReminder? row) =>
        new(row?.Enabled ?? false, row?.DayOfWeek, row?.LocalTime, row?.TimeZoneId, row?.UpdatedAtUtc);

    internal static WeeklyCheckInResponse Map(WeeklyCheckIn row) => new(row.Id, row.RecordedAtUtc, row.LocalDate,
        row.WeekStart, row.TimeZoneId, row.ConsentVersion, row.Source, row.HeightCm, row.WeightKg,
        row.TargetWeightKg, row.Bmi, row.WaistCm, row.SleepQuality, row.Fatigue, row.Rpe,
        row.Recovery, row.PainOrLimitation, row.AvailabilityMask is int mask ? CoreLocalCalendar.Weekdays(mask) : null, row.Notes);
}
