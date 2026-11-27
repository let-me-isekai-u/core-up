using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace CoreUp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class PremiumBankTransferCheckout : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(name: "CK_premium_source", table: "premium_entitlements");
            migrationBuilder.AddCheckConstraint(name: "CK_premium_source", table: "premium_entitlements",
                sql: "\"Source\" IN ('AdminDemoGrant', 'SandboxBankTransfer', 'BankTransfer')");

            migrationBuilder.AddColumn<string>(
                name: "ReceivingAccount",
                table: "premium_payment_orders",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ReceivingName",
                table: "premium_payment_orders",
                type: "character varying(120)",
                maxLength: 120,
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(name: "CK_premium_source", table: "premium_entitlements");
            migrationBuilder.AddCheckConstraint(name: "CK_premium_source", table: "premium_entitlements",
                sql: "\"Source\" IN ('AdminDemoGrant', 'SandboxBankTransfer')");

            migrationBuilder.DropColumn(
                name: "ReceivingAccount",
                table: "premium_payment_orders");

            migrationBuilder.DropColumn(
                name: "ReceivingName",
                table: "premium_payment_orders");
        }
    }
}
