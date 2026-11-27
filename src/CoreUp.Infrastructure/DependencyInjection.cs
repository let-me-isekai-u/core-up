using CoreUp.Application;
using CoreUp.Infrastructure.Authentication;
using CoreUp.Infrastructure.Email;
using CoreUp.Infrastructure.Persistence;
using CoreUp.Infrastructure.Premium;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace CoreUp.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AddInfrastructure(this IServiceCollection services, IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("DefaultConnection");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            var password = configuration["POSTGRES_PASSWORD"];
            if (string.IsNullOrWhiteSpace(password))
                throw new InvalidOperationException("POSTGRES_PASSWORD is missing. Configure it in .env or environment variables.");
            connectionString = new NpgsqlConnectionStringBuilder
            {
                Host = configuration["POSTGRES_HOST"] ?? "localhost",
                Port = int.TryParse(configuration["POSTGRES_PORT"], out var port) ? port : 5432,
                Database = configuration["POSTGRES_DB"] ?? "coreup_db",
                Username = configuration["POSTGRES_USER"] ?? "coreup_user",
                Password = password
            }.ConnectionString;
        }

        services.AddDbContext<CoreUpDbContext>(options => options.UseNpgsql(connectionString));
        services.AddScoped<IApplicationDbContext>(sp => sp.GetRequiredService<CoreUpDbContext>());
        services.AddOptions<SmtpOptions>().Bind(configuration.GetSection("Smtp"))
            .Validate(options => !string.Equals(options.Host, "smtp.gmail.com", StringComparison.OrdinalIgnoreCase) ||
                (options.Port == 587 && options.EnableSsl && !string.IsNullOrWhiteSpace(options.Username) &&
                 !string.IsNullOrWhiteSpace(options.Password) &&
                 string.Equals(options.Username, options.From, StringComparison.OrdinalIgnoreCase)),
                "Gmail SMTP requires port 587, STARTTLS, local credentials, and a matching From address.")
            .ValidateOnStart();
        services.AddSingleton<SmtpEmailSender>();
        services.AddSingleton<IEmailSender>(sp => sp.GetRequiredService<SmtpEmailSender>());
        services.AddHostedService(sp => sp.GetRequiredService<SmtpEmailSender>());
        services.Configure<JwtOptions>(configuration.GetSection(JwtOptions.SectionName));
        services.AddScoped<IJwtTokenService, JwtTokenService>();
        services.AddScoped<IGoogleTokenVerifier, GoogleTokenVerifier>();
        services.AddScoped<GoogleIdentityService>();
        services.AddScoped<WeeklyCheckInService>();
        services.AddScoped<TrainingRecommendationService>();
        services.AddScoped<RecoveryScheduleService>();
        services.AddScoped<NutritionGuidanceService>();
        services.AddScoped<SurveyReadinessService>();
        services.Configure<PremiumPaymentOptions>(configuration.GetSection("Payment"));
        services.Configure<TingoSheetOptions>(configuration.GetSection("TingoSheet"));
        services.AddHttpClient<ITingoSheetOrderReview, TingoSheetOrderReview>(client =>
        {
            client.Timeout = TimeSpan.FromSeconds(12);
            client.MaxResponseContentBufferSize = 1_048_576;
        }).ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false })
            .RemoveAllLoggers();
        services.AddScoped<IPremiumPaymentProvider, LocalSandboxPaymentProvider>();
        services.AddScoped<PremiumPaymentService>();
        return services;
    }
}
