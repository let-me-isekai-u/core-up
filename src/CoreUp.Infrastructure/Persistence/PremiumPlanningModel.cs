using CoreUp.Domain;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Infrastructure.Persistence;

internal static class PremiumPlanningModel
{
    public static void Configure(ModelBuilder model)
    {
        model.Entity<SurveyDraft>(e =>
        {
            e.ToTable("survey_drafts");
            e.HasKey(x => new { x.UserId, x.Section });
            e.Property(x => x.Section).HasConversion<string>().HasMaxLength(16);
            e.Property(x => x.Consent).HasConversion<string>().HasMaxLength(16);
            e.Property(x => x.ConsentVersion).HasMaxLength(24);
            e.Property(x => x.Revision).IsConcurrencyToken();
            e.Property(x => x.Inputs).HasColumnType("jsonb");
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId);
        });
        model.Entity<PremiumPaymentOrder>(e =>
        {
            e.ToTable("premium_payment_orders");
            e.Property(x => x.State).HasConversion<string>().HasMaxLength(16).IsConcurrencyToken();
            e.Property(x => x.Provider).HasMaxLength(32);
            e.Property(x => x.Product).HasMaxLength(40);
            e.Property(x => x.Currency).HasMaxLength(3);
            e.Property(x => x.ProviderOrderReference).HasMaxLength(120);
            e.Property(x => x.TransactionReference).HasMaxLength(120);
            e.Property(x => x.ReceivingAccount).HasMaxLength(40);
            e.Property(x => x.ReceivingName).HasMaxLength(120);
            e.Property(x => x.CheckoutUrl).HasMaxLength(2048);
            e.HasIndex(x => new { x.Provider, x.ProviderOrderReference }).IsUnique();
            e.HasIndex(x => new { x.Provider, x.TransactionReference }).IsUnique();
            e.HasIndex(x => x.UserId);
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId).OnDelete(DeleteBehavior.Restrict);
        });
        model.Entity<CheckInReminder>(e =>
        {
            e.ToTable("check_in_reminders");
            e.HasKey(x => x.UserId);
            e.Property(x => x.DayOfWeek).HasConversion<string>().HasMaxLength(12);
            e.Property(x => x.TimeZoneId).HasMaxLength(100);
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId);
        });
        model.Entity<WeeklyCheckIn>(e =>
        {
            e.ToTable("weekly_check_ins");
            e.HasIndex(x => new { x.UserId, x.WeekStart }).IsUnique();
            e.Property(x => x.Recovery).HasConversion<string>().HasMaxLength(16);
            e.Property(x => x.TimeZoneId).HasMaxLength(100);
            e.Property(x => x.ConsentVersion).HasMaxLength(24);
            e.Property(x => x.Source).HasMaxLength(24);
            e.Property(x => x.Notes).HasMaxLength(500);
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId);
        });
        model.Entity<TrainingProposal>(e =>
        {
            e.ToTable("training_proposals");
            e.HasIndex(x => new { x.UserId, x.CreatedAtUtc });
            e.Property(x => x.State).HasConversion<string>().HasMaxLength(16).IsConcurrencyToken();
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId);
            e.HasOne<WeeklyCheckIn>().WithMany().HasForeignKey(x => x.CheckInId).OnDelete(DeleteBehavior.Restrict);
            e.HasOne<WorkoutPlan>().WithMany().HasForeignKey(x => x.WorkoutPlanId).OnDelete(DeleteBehavior.Restrict);
        });
        model.Entity<CoreCalendarDay>(e =>
        {
            e.ToTable("core_calendar_days");
            e.Property(x => x.TimeZoneId).HasMaxLength(100);
            e.Property(x => x.Kind).HasConversion<string>().HasMaxLength(16);
            e.HasIndex(x => new { x.UserId, x.LocalDate }).IsUnique().HasFilter("\"IsCurrent\"");
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId);
            e.HasOne<WorkoutPlan>().WithMany().HasForeignKey(x => x.WorkoutPlanId).OnDelete(DeleteBehavior.Restrict);
        });
        model.Entity<WorkoutSession>(e =>
        {
            e.HasIndex(x => x.ScheduleDayId).IsUnique().HasFilter("\"ScheduleDayId\" IS NOT NULL AND \"Status\" <> 'Cancelled'");
            e.HasOne<CoreCalendarDay>().WithMany().HasForeignKey(x => x.ScheduleDayId).OnDelete(DeleteBehavior.Restrict);
        });
    }
}
