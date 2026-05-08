import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/app_logo.dart';
import '../../services/api_service.dart';
import '../../services/websocket_service.dart';
import '../../widgets/server_chart_widget.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  List<dynamic> servers = [];
  List<dynamic> alerts  = [];
  bool loading          = true;
  String error          = '';
  Timer? _autoRefresh;
  int _countdown        = 30;
  StreamSubscription? _wsSub;
  bool _wsConnected     = false;

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _fadeAnimation = CurvedAnimation(
        parent: _fadeController, curve: Curves.easeOut);
    loadData();
    _startAutoRefresh();
    _connectWebSocket();
  }

  void _connectWebSocket() {
    wsService.connect();
    _wsSub = wsService.stream.listen((data) {
      if (!mounted) return;
      if (data['type'] == 'metrics_update') {
        setState(() {
          if (data['servers'] != null) servers = data['servers'];
          if (data['alerts']  != null) alerts  = data['alerts'];
          _wsConnected = true;
          // Reset countdown since we got live data
          _countdown = 30;
        });
        _fadeController.forward(from: 0);
      }
    });
  }

  void _startAutoRefresh() {
    _autoRefresh = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() {
        _countdown--;
        if (_countdown <= 0) { _countdown = 30; loadData(); }
      });
    });
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    _wsSub?.cancel();
    _fadeController.dispose();
    super.dispose();
  }

  Future<void> loadData() async {
    if (!loading) setState(() { loading = true; error = ''; });
    try {
      final results = await Future.wait([
        ApiService.getServers(),
        ApiService.getAlerts(),
      ]);
      setState(() {
        servers = results[0];
        alerts  = results[1];
        loading = false;
      });
      _fadeController.forward(from: 0);
    } catch (e) {
      setState(() { error = e.toString(); loading = false; });
    }
  }

  int get healthyCount  => servers.where((s) => s['status'] == 'healthy').length;
  int get criticalCount => servers.where((s) => s['status'] == 'critical').length;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = AppTheme.bg(context);

    return Scaffold(
      backgroundColor: bgColor,
      body: loading && servers.isEmpty
          ? _buildLoading(context)
          : error.isNotEmpty && servers.isEmpty
              ? _buildError(context)
              : _buildContent(context, isDark),
    );
  }

  Widget _buildLoading(BuildContext context) {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const AppLogo(size: 56),
        const SizedBox(height: 20),
        Text('Connecting to AWS...',
            style: GoogleFonts.inter(
                color: AppTheme.textSecondary(context), fontSize: 15)),
        const SizedBox(height: 16),
        SizedBox(
          width: 200,
          child: LinearProgressIndicator(
              color: AppColors.accent,
              backgroundColor: AppTheme.cardBorder(context)),
        ),
      ]),
    );
  }

  Widget _buildError(BuildContext context) {
    final cardColor = AppTheme.card(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.critical.withValues(alpha: 0.4)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded,
                color: AppColors.critical, size: 40),
            const SizedBox(height: 12),
            Text('Connection Failed',
                style: GoogleFonts.inter(
                    color: AppTheme.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(error,
                style: TextStyle(
                    color: AppTheme.textSecondary(context), fontSize: 12),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: loadData,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, bool isDark) {
    final textPrimary = AppTheme.textPrimary(context);
    final textMuted   = AppTheme.textMuted(context);
    final cardColor   = AppTheme.card(context);
    final borderColor = AppTheme.cardBorder(context);

    return FadeTransition(
      opacity: _fadeAnimation,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // ── Header ────────────────────────────
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Dashboard',
                        style: GoogleFonts.inter(
                          color: textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        )),
                    Text('Real-time cloud overview',
                        style: TextStyle(
                            color: textMuted, fontSize: 12)),
                  ],
                ),
                Row(children: [
                  if (_wsConnected)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: AppColors.success.withValues(alpha: 0.4)),
                      ),
                      child: Row(children: [
                        Container(
                          width: 6, height: 6,
                          decoration: const BoxDecoration(
                              color: AppColors.success,
                              shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        const Text('Live',
                            style: TextStyle(
                                color: AppColors.success,
                                fontSize: 11,
                                fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(children: [
                      Icon(Icons.timer_outlined,
                          color: AppColors.accent, size: 13),
                      const SizedBox(width: 4),
                      Text('${_countdown}s',
                          style: const TextStyle(
                              color: AppColors.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () {
                      setState(() => _countdown = 30);
                      loadData();
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: AppColors.primaryGradient),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.refresh_rounded,
                          color: Colors.white, size: 16),
                    ),
                  ),
                ]),
              ],
            ),

            const SizedBox(height: 20),

            // ── Status banner ─────────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: criticalCount > 0
                      ? [
                          AppColors.critical.withValues(alpha: 0.15),
                          AppColors.warning.withValues(alpha: 0.1),
                        ]
                      : [
                          AppColors.success.withValues(alpha: 0.12),
                          AppColors.accent.withValues(alpha: 0.08),
                        ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: criticalCount > 0
                      ? AppColors.critical.withValues(alpha: 0.4)
                      : AppColors.success.withValues(alpha: 0.4),
                ),
              ),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: criticalCount > 0
                        ? AppColors.critical.withValues(alpha: 0.2)
                        : AppColors.success.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    criticalCount > 0
                        ? Icons.warning_amber_rounded
                        : Icons.verified_rounded,
                    color: criticalCount > 0
                        ? AppColors.critical
                        : AppColors.success,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        criticalCount > 0
                            ? 'Action Required'
                            : 'All Systems Healthy',
                        style: TextStyle(
                          color: criticalCount > 0
                              ? AppColors.critical
                              : AppColors.success,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        criticalCount > 0
                            ? '$criticalCount critical server(s) · Auto-healing active'
                            : '${servers.length} servers running normally',
                        style: TextStyle(
                            color: textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Text('${alerts.length} alerts',
                    style: TextStyle(
                        color: textMuted, fontSize: 11)),
              ]),
            ),

            const SizedBox(height: 20),

            // ── Metric cards ──────────────────────
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.6,
              children: [
                _metricCard(context,
                    label: 'Total Servers',
                    value: '${servers.length}',
                    icon: Icons.storage_rounded,
                    gradient: const [Color(0xFF00D4FF), Color(0xFF0099BB)],
                    subtitle: 'EC2 instances'),
                _metricCard(context,
                    label: 'Healthy',
                    value: '$healthyCount',
                    icon: Icons.check_circle_rounded,
                    gradient: const [Color(0xFF10B981), Color(0xFF059669)],
                    subtitle: 'Running normally'),
                _metricCard(context,
                    label: 'Active Alerts',
                    value: '${alerts.length}',
                    icon: Icons.notifications_rounded,
                    gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
                    subtitle: 'Need attention'),
                _metricCard(context,
                    label: 'Critical',
                    value: '$criticalCount',
                    icon: Icons.dangerous_rounded,
                    gradient: const [Color(0xFFEF4444), Color(0xFFDC2626)],
                    subtitle: 'Immediate action'),
              ],
            ),

            const SizedBox(height: 20),

            // ── Server Metrics panel ──────────────
            _panel(
              context,
              title: 'Server Metrics',
              icon: Icons.bar_chart_rounded,
              iconGradient: const [Color(0xFF00D4FF), Color(0xFF7C3AED)],
              child: ServerChartsGrid(servers: servers),
            ),

            // ── Recent Alerts panel ───────────────
            if (alerts.isNotEmpty) ...[
              const SizedBox(height: 16),
              _panel(
                context,
                title: 'Recent Alerts',
                icon: Icons.notifications_rounded,
                iconGradient: const [Color(0xFFF59E0B), Color(0xFFEF4444)],
                child: Column(
                  children: alerts
                      .take(3)
                      .map((a) => _alertRow(context, a))
                      .toList(),
                ),
              ),
            ],

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // ── Modern panel ─────────────────────────────
  Widget _panel(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<Color> iconGradient,
    required Widget child,
  }) {
    final cardColor   = AppTheme.card(context);
    final borderColor = AppTheme.cardBorder(context);
    final textPrimary = AppTheme.textPrimary(context);

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: iconGradient),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: Colors.white, size: 14),
              ),
              const SizedBox(width: 10),
              Text(title,
                  style: GoogleFonts.inter(
                    color: textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  )),
            ]),
          ),
          Divider(height: 1, color: borderColor),
          Padding(
            padding: const EdgeInsets.all(14),
            child: child,
          ),
        ],
      ),
    );
  }

  // ── Modern metric card ────────────────────────
  Widget _metricCard(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
    required List<Color> gradient,
    required String subtitle,
  }) {
    final isDark    = Theme.of(context).brightness == Brightness.dark;
    final cardColor   = AppTheme.card(context);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: gradient[0].withValues(alpha: isDark ? 0.3 : 0.25)),
        boxShadow: [
          BoxShadow(
            color: gradient[0].withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: gradient),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: Colors.white, size: 16),
              ),
              Text(value,
                  style: GoogleFonts.inter(
                    color: gradient[0],
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    height: 1,
                  )),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: GoogleFonts.inter(
                    color: AppTheme.textPrimary(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  )),
              Text(subtitle,
                  style: TextStyle(
                      color: AppTheme.textMuted(context),
                      fontSize: 10)),
            ],
          ),
        ],
      ),
    );
  }

  // ── Alert row ─────────────────────────────────
  Widget _alertRow(BuildContext context, dynamic alert) {
    final borderColor = AppTheme.cardBorder(context);
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: borderColor, width: 0.5)),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: AppColors.warningGlow,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Icon(Icons.warning_rounded,
              color: AppColors.warning, size: 14),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(alert['message'] ?? 'Alert',
                  style: TextStyle(
                      color: AppTheme.textPrimary(context),
                      fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text(
                '${alert['serverId'] ?? ''} · ${alert['severity'] ?? ''}',
                style: TextStyle(
                    color: AppTheme.textMuted(context),
                    fontSize: 10),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(
              horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.4)),
          ),
          child: Text(
            (alert['severity'] ?? 'WARN').toUpperCase(),
            style: const TextStyle(
                color: AppColors.warning,
                fontSize: 10,
                fontWeight: FontWeight.bold),
          ),
        ),
      ]),
    );
  }
}
