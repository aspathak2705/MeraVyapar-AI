import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../domain/local_financial_intelligence_engine.dart';
import '../domain/local_cashflow_forecasting_engine.dart';
import '../domain/local_fig_service.dart';
import '../../auth/data/local_auth_repository.dart';

// Riverpod Providers for Local Financial Intelligence
final localFinancialIntelligenceEngineProvider = Provider((ref) => LocalFinancialIntelligenceEngine());
final localCashFlowForecastingEngineProvider = Provider((ref) => LocalCashFlowForecastingEngine());
final localFigServiceProvider = Provider((ref) => LocalFinancialIntelligenceGraphService());

final financialPositionMetricsProvider = FutureProvider.autoDispose<FinancialPositionMetrics>((ref) async {
  final authRepo = ref.watch(localAuthRepositoryProvider);
  final merchantId = authRepo.activeMerchantId;
  if (merchantId == null) {
    throw StateError('Merchant session is locked or uninitialized');
  }
  final engine = ref.watch(localFinancialIntelligenceEngineProvider);
  return await engine.calculatePosition(merchantId: merchantId);
});

final topCounterpartiesProvider = FutureProvider.autoDispose<List<CounterpartyConcentration>>((ref) async {
  final authRepo = ref.watch(localAuthRepositoryProvider);
  final merchantId = authRepo.activeMerchantId;
  if (merchantId == null) return [];
  final engine = ref.watch(localFinancialIntelligenceEngineProvider);
  return await engine.getTopCounterparties(merchantId: merchantId);
});

final dailyExpensePointsProvider = FutureProvider.autoDispose<List<DailyExpensePoint>>((ref) async {
  final authRepo = ref.watch(localAuthRepositoryProvider);
  final merchantId = authRepo.activeMerchantId;
  if (merchantId == null) return [];
  final engine = ref.watch(localFinancialIntelligenceEngineProvider);
  return await engine.getDailyExpensePoints(merchantId: merchantId, days: 4);
});

final weeklyExpenseBreakdownProvider = FutureProvider.autoDispose<WeeklyExpenseBreakdown>((ref) async {
  final authRepo = ref.watch(localAuthRepositoryProvider);
  final merchantId = authRepo.activeMerchantId;
  if (merchantId == null) {
    throw StateError('Merchant session is locked or uninitialized');
  }
  final engine = ref.watch(localFinancialIntelligenceEngineProvider);
  return await engine.getWeeklyExpenseBreakdown(merchantId: merchantId);
});

final cashFlowForecastProvider = FutureProvider.autoDispose<CashFlowForecastResult>((ref) async {
  final authRepo = ref.watch(localAuthRepositoryProvider);
  final merchantId = authRepo.activeMerchantId;
  if (merchantId == null) {
    throw StateError('Merchant session is locked or uninitialized');
  }
  final engine = ref.watch(localCashFlowForecastingEngineProvider);
  return await engine.generateForecast(merchantId: merchantId, horizonDays: 14);
});

/// Comprehensive Financial Intelligence Dashboard Screen
class UnifiedFinancialIntelligenceScreen extends ConsumerWidget {
  final VoidCallback? onBack;
  final void Function(String route, [Map<String, dynamic>? args])? onNavigate;

  const UnifiedFinancialIntelligenceScreen({super.key, this.onBack, this.onNavigate});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final positionAsync = ref.watch(financialPositionMetricsProvider);
    final forecastAsync = ref.watch(cashFlowForecastProvider);
    final counterpartiesAsync = ref.watch(topCounterpartiesProvider);
    final dailyExpensesAsync = ref.watch(dailyExpensePointsProvider);
    final weeklyExpenseAsync = ref.watch(weeklyExpenseBreakdownProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Financial Intelligence'),
        leading: onBack != null
            ? IconButton(
                icon: const Icon(AppIcons.arrowBack),
                tooltip: 'Back',
                onPressed: onBack,
              )
            : null,
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: 'Refresh Intelligence',
            onPressed: () {
              ref.invalidate(financialPositionMetricsProvider);
              ref.invalidate(cashFlowForecastProvider);
              ref.invalidate(topCounterpartiesProvider);
              ref.invalidate(dailyExpensePointsProvider);
              ref.invalidate(weeklyExpenseBreakdownProvider);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(financialPositionMetricsProvider);
            ref.invalidate(cashFlowForecastProvider);
            ref.invalidate(topCounterpartiesProvider);
            ref.invalidate(dailyExpensePointsProvider);
            ref.invalidate(weeklyExpenseBreakdownProvider);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Position Card
                positionAsync.when(
                  loading: () => const Center(child: Padding(padding: EdgeInsets.all(24.0), child: CircularProgressIndicator())),
                  error: (err, _) => Card(
                    color: Colors.red.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text('Position Calculation Error: $err', style: const TextStyle(color: Colors.red)),
                    ),
                  ),
                  data: (metrics) => _buildPositionCard(context, metrics),
                ),
                const SizedBox(height: 20),

                // 2. Daily & Weekly Expense Intelligence (CategoryLite)
                const Text('Expense Intelligence (Daily & Weekly)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                dailyExpensesAsync.when(
                  loading: () => const Center(child: Padding(padding: EdgeInsets.all(16.0), child: CircularProgressIndicator())),
                  error: (err, _) => const SizedBox.shrink(),
                  data: (dailyPoints) => weeklyExpenseAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                    data: (weekly) => _buildExpenseIntelligenceCard(context, dailyPoints, weekly),
                  ),
                ),
                const SizedBox(height: 20),

                // 3. Cash Flow Forecast Outlook
                const Text('Cash Flow Outlook (14-Day Estimate)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                forecastAsync.when(
                  loading: () => const Center(child: Padding(padding: EdgeInsets.all(24.0), child: CircularProgressIndicator())),
                  error: (err, _) => Card(
                    color: Colors.red.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text('Forecast Error: $err', style: const TextStyle(color: Colors.red)),
                    ),
                  ),
                  data: (forecast) => _buildForecastCard(forecast),
                ),
                const SizedBox(height: 20),

                // 4. Counterparty Concentration
                const Text('Top Counterparty Concentration', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                counterpartiesAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (cps) => _buildCounterpartyList(cps),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPositionCard(BuildContext context, FinancialPositionMetrics metrics) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Net Cash Movement', style: TextStyle(color: Colors.grey, fontSize: 14)),
                Text('${metrics.transactionCount} transactions', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '₹${metrics.netCashMovementInr.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: metrics.netCashMovementPaise >= 0 ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Total Inflows', style: TextStyle(color: Colors.grey, fontSize: 12)),
                      Text('₹${metrics.totalInflowsInr.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Total Outflows', style: TextStyle(color: Colors.grey, fontSize: 12)),
                      Text('₹${metrics.totalOutflowsInr.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Receivables Due', style: TextStyle(color: Colors.grey, fontSize: 12)),
                      Text('₹${metrics.totalReceivablesInr.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blue)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Overdue Inflows', style: TextStyle(color: Colors.grey, fontSize: 12)),
                      Text('₹${metrics.totalOverdueReceivablesInr.toStringAsFixed(2)}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.orange.shade800)),
                    ],
                  ),
                ),
              ],
            ),
            if (metrics.totalReceivablesPaise > 0 || metrics.totalOverdueReceivablesPaise > 0) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.arrow_forward, size: 16),
                label: Text(
                  metrics.overduePromiseCount > 0
                      ? 'Review ${metrics.overduePromiseCount} Overdue Receivables'
                      : 'Review Prioritized Receivables',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF166534),
                  minimumSize: const Size.fromHeight(40),
                ),
                onPressed: () => onNavigate?.call('/receivables'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExpenseIntelligenceCard(
    BuildContext context,
    List<DailyExpensePoint> dailyPoints,
    WeeklyExpenseBreakdown weekly,
  ) {
    final maxPaise = dailyPoints.fold<int>(1, (max, p) => p.totalExpensePaise > max ? p.totalExpensePaise : max);

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Weekly Total', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    Text(
                      '₹${weekly.totalExpenseInr.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('Daily Average', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    Text(
                      '₹${weekly.averageDailyExpenseInr.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 24),
            const Text('Recent 4-Day Daily Outflows', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.blueGrey)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: dailyPoints.map((point) {
                final ratio = maxPaise > 0 ? (point.totalExpensePaise / maxPaise).clamp(0.08, 1.0) : 0.08;
                final topCatClean = point.topCategory != 'NONE' ? point.topCategory.replaceAll('_', ' ') : 'No expenses';
                final semanticText = '${point.dayName}: ₹${point.totalExpenseInr.toInt()}, top category: $topCatClean';

                return Semantics(
                  label: semanticText,
                  container: true,
                  child: Column(
                    children: [
                      Text(
                        point.totalExpensePaise > 0 ? '₹${(point.totalExpenseInr).toInt()}' : '₹0',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.lightTextSecondary),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 28,
                        height: 64 * ratio,
                        decoration: BoxDecoration(
                          color: point.totalExpensePaise > 0 ? AppColors.error : AppColors.lightBorder,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        point.dayName,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                      if (point.topCategory != 'NONE')
                        Padding(
                          padding: const EdgeInsets.only(top: 2.0),
                          child: Text(
                            point.topCategory.replaceAll('_', ' '),
                            style: const TextStyle(fontSize: 8, color: AppColors.lightTextMuted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                );
              }).toList(),
            ),
            if (weekly.categoryTotalsPaise.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Divider(height: 16),
              const Text('Weekly Spending by Category', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: weekly.categoryTotalsPaise.entries.map((e) {
                  final catName = e.key.replaceAll('_', ' ');
                  final inr = (e.value / 100.0).toStringAsFixed(0);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      '$catName: ₹$inr',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF334155)),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildForecastCard(CashFlowForecastResult forecast) {
    if (forecast.status == ForecastStatus.insufficientHistory) {
      return Card(
        color: Colors.amber.shade50,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amber.shade900),
                  const SizedBox(width: 8),
                  Text('Data Sufficiency Warning', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.amber.shade900)),
                ],
              ),
              const SizedBox(height: 8),
              Text(forecast.statusMessage, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      );
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Projected 14-Day Net Movement',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(4)),
                  child: const Text('Deterministic Forecast', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.blue)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '₹${(forecast.totalProjectedNetPaise / 100.0).toStringAsFixed(2)}',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: forecast.totalProjectedNetPaise >= 0 ? Colors.green.shade800 : Colors.red.shade800),
            ),
            const SizedBox(height: 12),
            Text(forecast.statusMessage, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const Divider(height: 20),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: min(forecast.dailyProjections.length, 5),
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final proj = forecast.dailyProjections[idx];
                final dateStr = '${proj.date.day}/${proj.date.month}';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(dateStr, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                      Text('+₹${proj.projectedInflowInr.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, color: Colors.green)),
                      Text('-₹${proj.projectedOutflowInr.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, color: Colors.red)),
                      Text(
                        '₹${proj.projectedNetInr.toStringAsFixed(0)}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: proj.projectedNetPaise >= 0 ? Colors.green.shade700 : Colors.red.shade700),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCounterpartyList(List<CounterpartyConcentration> counterparties) {
    if (counterparties.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16.0),
          child: Text('No counterparties identified yet.', style: TextStyle(color: Colors.grey)),
        ),
      );
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: counterparties.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, idx) {
          final cp = counterparties[idx];
          return ListTile(
            title: Text(cp.counterpartyName, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${cp.transactionCount} transactions | ${cp.volumePercentage}% of total volume'),
            trailing: Text('₹${(cp.totalVolumePaise / 100.0).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          );
        },
      ),
    );
  }
}
