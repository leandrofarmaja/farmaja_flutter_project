import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../pharmacies/domain/pharmacy_model.dart';
import '../../../pharmacies/domain/pharmacy_payment_model.dart';
import '../../../reviews/domain/review_model.dart';
import '../../domain/admin_notification_model.dart';
import '../providers/admin_subscription_provider.dart';
import '../providers/admin_reviews_provider.dart';
import '../widgets/admin_reviews_moderation_tab.dart';
import '../widgets/admin_reviews_analytics_tab.dart';

class AdminSubscriptionsScreen extends ConsumerStatefulWidget {
  const AdminSubscriptionsScreen({super.key});

  @override
  ConsumerState<AdminSubscriptionsScreen> createState() =>
      _AdminSubscriptionsScreenState();
}

class _AdminSubscriptionsScreenState
    extends ConsumerState<AdminSubscriptionsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  String _selectedFilter = 'Todos';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  String _operationMessage(String operation, String? error) {
    if (error != null && error.trim().isNotEmpty) {
      return '$operation. Atenção: alguns dados não foram actualizados. '
          'Actualize o painel para confirmar.';
    }
    return operation;
  }

  String _formatKz(num value) {
    return '${value.toStringAsFixed(0)} Kz';
  }

  // ============================================================
  // TERMINAR SESSÃO
  // ============================================================

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Terminar sessão'),
        content: const Text(
          'Queres sair do painel de administração do FARCLIK?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      await ref.read(authProvider.notifier).logout();

      if (!mounted) return;
      context.go('/login');
    } catch (e) {
      _showMessage(
        'Não foi possível terminar a sessão: $e',
        isError: true,
      );
    }
  }

  // ============================================================
  // GERIR SUBSCRIÇÃO
  // ============================================================

  void _showChangeStatusDialog(PharmacyModel pharm) {
    String selectedStatus = pharm.subscriptionStatus;
    int extendMonths = 1;
    bool isSaving = false;
    String? dialogError;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: Text('Gerir Subscrição: ${pharm.name}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Estado da Subscrição:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: selectedStatus,
                    items: const [
                      DropdownMenuItem(
                        value: 'trial',
                        child: Text('Trial Gratuito (3 Meses)'),
                      ),
                      DropdownMenuItem(
                        value: 'active',
                        child: Text('Ativo (Mensalidade Paga)'),
                      ),
                      DropdownMenuItem(
                        value: 'expired',
                        child: Text('Expirado (Aguarda Pagamento)'),
                      ),
                      DropdownMenuItem(
                        value: 'blocked',
                        child: Text('Bloqueado (Acesso Suspenso)'),
                      ),
                    ],
                    onChanged: isSaving
                        ? null
                        : (val) {
                            if (val != null) {
                              setModalState(() {
                                selectedStatus = val;
                                dialogError = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  if (selectedStatus == 'active') ...[
                    const Text(
                      'Período de Renovação:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    DropdownButtonFormField<int>(
                      initialValue: extendMonths,
                      items: const [
                        DropdownMenuItem(
                          value: 1,
                          child: Text('1 Mês (15.000 Kz)'),
                        ),
                        DropdownMenuItem(
                          value: 3,
                          child: Text('3 Meses (45.000 Kz)'),
                        ),
                        DropdownMenuItem(
                          value: 6,
                          child: Text('6 Meses (90.000 Kz)'),
                        ),
                        DropdownMenuItem(
                          value: 12,
                          child: Text('12 Meses (180.000 Kz)'),
                        ),
                      ],
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() {
                                  extendMonths = val;
                                });
                              }
                            },
                    ),
                  ],
                  if (dialogError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      dialogError!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          setModalState(() {
                            isSaving = true;
                            dialogError = null;
                          });

                          DateTime? newDueDate;

                          if (selectedStatus == 'active') {
                            newDueDate = DateTime.now().add(
                              Duration(days: 30 * extendMonths),
                            );
                          } else if (selectedStatus == 'trial') {
                            newDueDate = DateTime.now().add(
                              const Duration(days: 90),
                            );
                          }

                          try {
                            final success = await ref
                                .read(adminSubscriptionProvider.notifier)
                                .setPharmacyStatus(
                                  pharm.id,
                                  selectedStatus,
                                  customDueDate: newDueDate,
                                );

                            if (!mounted || !dialogContext.mounted) return;

                            final currentState =
                                ref.read(adminSubscriptionProvider);

                            if (!success) {
                              setModalState(() {
                                isSaving = false;
                                dialogError = currentState.error ??
                                    'Não foi possível actualizar a subscrição.';
                              });
                              return;
                            }

                            Navigator.pop(dialogContext);

                            _showMessage(
                              _operationMessage(
                                'Subscrição de ${pharm.name} actualizada.',
                                currentState.error,
                              ),
                            );
                          } catch (e) {
                            setModalState(() {
                              isSaving = false;
                              dialogError = 'Erro ao guardar: $e';
                            });
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Guardar Alterações'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ============================================================
  // VALIDAR COMPROVATIVO
  // ============================================================

  void _showProofDialog(PharmacyPaymentModel pay) {
    int extendMonths = pay.periodMonths;
    bool isProcessing = false;
    String? dialogError;

    final proofPath = pay.proofUrl?.trim() ?? '';
    final isPdf = proofPath.toLowerCase().split('?').first.endsWith('.pdf');

    // O comprovativo está num bucket privado: o caminho guardado na BD
    // não é um URL público. O provider pede um URL temporário ao serviço.
    final proofUrlFuture = ref
        .read(adminSubscriptionProvider.notifier)
        .createPaymentProofSignedUrl(proofPath);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            Future<void> processPayment({required bool approve}) async {
              if (isProcessing) return;

              setModalState(() {
                isProcessing = true;
                dialogError = null;
              });

              try {
                final notifier =
                    ref.read(adminSubscriptionProvider.notifier);

                final success = approve
                    ? await notifier.approvePayment(
                        pay.id,
                        pay.pharmacyId,
                        extendMonths,
                      )
                    : await notifier.rejectPayment(
                        pay.id,
                        'Comprovativo inválido ou valor incorreto',
                      );

                if (!mounted || !dialogContext.mounted) return;

                final currentState =
                    ref.read(adminSubscriptionProvider);

                if (!success) {
                  setModalState(() {
                    isProcessing = false;
                    dialogError = currentState.error ??
                        'Não foi possível processar o pagamento.';
                  });
                  return;
                }

                Navigator.pop(dialogContext);

                _showMessage(
                  _operationMessage(
                    approve
                        ? 'Pagamento aprovado com sucesso.'
                        : 'Comprovativo rejeitado.',
                    currentState.error,
                  ),
                );
              } catch (e) {
                if (!dialogContext.mounted) return;
                setModalState(() {
                  isProcessing = false;
                  dialogError = 'Erro ao processar o pagamento: $e';
                });
              }
            }

            return AlertDialog(
              title: Text('Validar Comprovativo: ${pay.pharmacyName}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Valor: ${pay.amount.toInt()} Kz',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                    ),
                    Text('Método: ${pay.paymentMethod}'),
                    Text('Referência: ${pay.referenceNumber ?? 'N/A'}'),
                    if (pay.notes != null) Text('Obs: ${pay.notes}'),
                    const SizedBox(height: 12),
                    FutureBuilder<String>(
                      future: proofUrlFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const SizedBox(
                            height: 150,
                            child: Center(
                              child: CircularProgressIndicator(),
                            ),
                          );
                        }

                        if (snapshot.hasError ||
                            !snapshot.hasData ||
                            snapshot.data!.trim().isEmpty) {
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.orange.shade200,
                              ),
                            ),
                            child: const Text(
                              'Não foi possível carregar o comprovativo. '
                              'Verifique o acesso ao ficheiro e tente novamente.',
                            ),
                          );
                        }

                        final signedUrl = snapshot.data!;

                        if (isPdf) {
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.red.shade100,
                              ),
                            ),
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.picture_as_pdf_rounded,
                                  color: Colors.red,
                                  size: 42,
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Comprovativo em formato PDF',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    try {
                                      final opened = await launchUrl(
                                        Uri.parse(signedUrl),
                                        mode: LaunchMode.externalApplication,
                                      );
                                      if (!opened && mounted) {
                                        _showMessage(
                                          'Não foi possível abrir o PDF. '
                                          'Verifique se existe uma aplicação '
                                          'compatível instalada.',
                                          isError: true,
                                        );
                                      }
                                    } catch (e) {
                                      if (mounted) {
                                        _showMessage(
                                          'Erro ao abrir o comprovativo: $e',
                                          isError: true,
                                        );
                                      }
                                    }
                                  },
                                  icon: const Icon(Icons.open_in_new_rounded),
                                  label: const Text('Abrir comprovativo PDF'),
                                ),
                              ],
                            ),
                          );
                        }

                        return ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            signedUrl,
                            height: 220,
                            width: double.infinity,
                            fit: BoxFit.contain,
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              return const SizedBox(
                                height: 150,
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            },
                            errorBuilder: (context, error, stack) {
                              return Container(
                                height: 120,
                                width: double.infinity,
                                color: Colors.grey.shade200,
                                alignment: Alignment.center,
                                child: const Text(
                                  'Não foi possível apresentar a imagem '
                                  'do comprovativo.',
                                  textAlign: TextAlign.center,
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        dialogError!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: isProcessing
                      ? null
                      : () => processPayment(approve: false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                  ),
                  child: const Text('Rejeitar'),
                ),
                FilledButton(
                  onPressed: isProcessing
                      ? null
                      : () => processPayment(approve: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green,
                  ),
                  child: isProcessing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Aprovar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ============================================================
  // ECRÃ PRINCIPAL
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adminSubscriptionProvider);
    final reviewsState = ref.watch(adminReviewsProvider);
    final pendingModCount =
        reviewsState.pendingModerationReviews.length;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Painel Geral de Administração',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              'FARCLIK Angola 🇦🇴 • Subscrições & Moderação',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondaryLight,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.local_pharmacy_outlined),
            tooltip: 'Candidaturas de Farmácias',
            onPressed: () {
              context.push('/admin/pharmacy-applications');
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualizar Dados',
            onPressed: () {
              ref.read(adminSubscriptionProvider.notifier).loadAdminData();
              ref.read(adminReviewsProvider.notifier).loadReviewsData();
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Terminar sessão',
            onPressed: _logout,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: AppColors.primary,
          unselectedLabelColor: Colors.grey,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Farmácias (${state.totalPharmacies})'),
            Tab(
              child: Row(
                children: [
                  const Text('Pagamentos'),
                  if (state.pendingPaymentsCount > 0) ...[
                    const SizedBox(width: 6),
                    Badge(
                      label: Text('${state.pendingPaymentsCount}'),
                    ),
                  ],
                ],
              ),
            ),
            Tab(
              child: Row(
                children: [
                  const Text('Moderação'),
                  if (pendingModCount > 0) ...[
                    const SizedBox(width: 6),
                    Badge(
                      label: Text('$pendingModCount'),
                      backgroundColor: Colors.amber.shade900,
                    ),
                  ],
                ],
              ),
            ),
            const Tab(text: 'Relatório & Analytics 📊'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (state.isLoading)
            const LinearProgressIndicator(minHeight: 2),
          if (state.error != null && state.error!.trim().isNotEmpty)
            Material(
              color: Colors.orange.shade50,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.orange.shade900,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.error!,
                        style: TextStyle(
                          color: Colors.orange.shade900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildPharmaciesTab(state),
                _buildPaymentsTab(state),
                const AdminReviewsModerationTab(),
                const AdminReviewsAnalyticsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // INDICADORES GERAIS DA PLATAFORMA
  // ============================================================

  Widget _buildOverviewIndicators(AdminSubscriptionState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Visão geral da plataforma',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 2.15,
            children: [
              _buildOverviewCard(
                'Clientes registados',
                state.totalCustomers,
                Icons.people_alt_outlined,
                Colors.blue,
              ),
              _buildOverviewCard(
                'Total de farmácias',
                state.totalPharmacies,
                Icons.local_pharmacy_outlined,
                Colors.green,
              ),
              _buildOverviewCard(
                'Total de reservas',
                state.totalReservations,
                Icons.receipt_long_outlined,
                Colors.deepPurple,
              ),
              _buildOverviewCard(
                'Reservas pagas',
                state.confirmedPaymentsCount,
                Icons.verified_outlined,
                Colors.teal,
              ),
              _buildOverviewCard(
                'Reservas pendentes',
                state.pendingReservationsCount,
                Icons.hourglass_top_rounded,
                Colors.deepOrange,
              ),
              _buildOverviewCard(
                'Reservas expiradas',
                state.totalExpiredReservations,
                Icons.event_busy_outlined,
                Colors.red,
              ),
              _buildOverviewCard(
                'Volume de vendas confirmado',
                state.confirmedPaymentsValue,
                Icons.payments_outlined,
                Colors.orange.shade800,
                suffix: ' Kz',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildPeriodicStatsCard(state),
          const SizedBox(height: 12),
          _buildPopularMedicineCard(state),
        ],
      ),
    );
  }

  // ============================================================
  // ESTATÍSTICAS DIÁRIAS, SEMANAIS E MENSAIS
  // ============================================================

  Widget _buildPeriodicStatsCard(AdminSubscriptionState state) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF16A34A).withValues(alpha: 0.22),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.analytics_outlined,
                color: Color(0xFF15803D),
                size: 21,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Desempenho da plataforma',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Reservas e vendas com pagamento confirmado',
            style: TextStyle(
              fontSize: 11,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 14),
          _buildPeriodRow(
            'Hoje',
            state.dailyStats,
            Icons.today_outlined,
          ),
          const Divider(height: 20),
          _buildPeriodRow(
            'Últimos 7 dias',
            state.weeklyStats,
            Icons.date_range_outlined,
          ),
          const Divider(height: 20),
          _buildPeriodRow(
            'Este mês',
            state.monthlyStats,
            Icons.calendar_month_outlined,
          ),
          const SizedBox(height: 10),
          const Text(
            'As reservas são contabilizadas pela data de criação. '
            'As vendas são contabilizadas pela data da segunda confirmação.',
            style: TextStyle(
              fontSize: 10,
              color: Colors.black54,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodRow(
    String label,
    PlatformPeriodSummary summary,
    IconData icon,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFFDCFCE7),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            icon,
            color: const Color(0xFF15803D),
            size: 19,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 12,
                runSpacing: 5,
                children: [
                  _periodMetric(
                    'Reservas',
                    summary.reservations.toString(),
                    Colors.deepPurple,
                  ),
                  _periodMetric(
                    'Vendas',
                    summary.confirmedSales.toString(),
                    Colors.green.shade800,
                  ),
                  _periodMetric(
                    'Valor vendido',
                    _formatKz(summary.confirmedSalesValueKz),
                    Colors.blue.shade800,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _periodMetric(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            color: Colors.black54,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // MEDICAMENTO MAIS PROCURADO
  // ============================================================

  Widget _buildPopularMedicineCard(AdminSubscriptionState state) {
    final medicine = state.mostPopularMedicine;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF16A34A).withValues(alpha: 0.22),
        ),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            backgroundColor: Color(0xFFDCFCE7),
            child: Icon(
              Icons.medication_outlined,
              color: Color(0xFF15803D),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Medicamento mais procurado',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF166534),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  medicine?.medicineName ?? 'Sem dados disponíveis',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF15803D),
                  ),
                ),
                if (medicine != null)
                  Text(
                    '${medicine.reservationCount} '
                    '${medicine.reservationCount == 1 ? 'reserva' : 'reservas'}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF166534),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewCard(
    String label,
    num value,
    IconData icon,
    Color color, {
    String suffix = '',
  }) {
    final formattedValue = value is double
        ? value.toStringAsFixed(0)
        : value.toString();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$formattedValue$suffix',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // RESUMO DE VENDAS POR FARMÁCIA
  // ============================================================

  Widget _buildPharmacySalesSummary(
    AdminSubscriptionState state,
    PharmacyModel pharm,
  ) {
    final sales = state.salesForPharmacy(pharm.id);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF16A34A).withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.trending_up_rounded,
                color: Color(0xFF15803D),
                size: 19,
              ),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Desempenho comercial no FARCLIK',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF166534),
                  ),
                ),
              ),
              Icon(
                Icons.verified_rounded,
                color: Color(0xFF16A34A),
                size: 18,
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '${sales.confirmedSales} '
            '${sales.confirmedSales == 1 ? 'venda paga' : 'vendas pagas'}'
            ' • ${_formatKz(sales.confirmedValueKz)}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: Color(0xFF15803D),
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              _buildSalesMetric(
                'Pagas',
                sales.paidReservations,
                const Color(0xFF15803D),
              ),
              _buildSalesMetric(
                'Pendentes',
                sales.pendingReservations,
                Colors.deepOrange,
              ),
              _buildSalesMetric(
                'Expiradas',
                sales.expiredReservations,
                Colors.red,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSalesMetric(String label, int value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withValues(alpha: 0.20),
        ),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  // ============================================================
  // SEPARADOR FARMÁCIAS
  // ============================================================

  Widget _buildPharmaciesTab(AdminSubscriptionState state) {
    final filtered = state.pharmacies.where((p) {
      if (_selectedFilter != 'Todos' &&
          p.subscriptionStatus != _selectedFilter) {
        return false;
      }

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();

        return p.name.toLowerCase().contains(q) ||
            p.province.toLowerCase().contains(q);
      }

      return true;
    }).toList();

    if (state.isLoading && state.pharmacies.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _buildOverviewIndicators(state),

        if (state.expiredReservationsError != null &&
            state.expiredReservationsError!.trim().isNotEmpty)
          _buildErrorNotice(
            'Não foi possível carregar a contagem de reservas expiradas. '
            'Detalhe: ${state.expiredReservationsError}',
            Colors.red,
          ),

        if (state.salesError != null &&
            state.salesError!.trim().isNotEmpty)
          _buildErrorNotice(
            'Não foi possível carregar os indicadores de vendas. '
            'Detalhe: ${state.salesError}',
            Colors.orange,
          ),

        if (state.popularMedicinesError != null &&
            state.popularMedicinesError!.trim().isNotEmpty)
          _buildErrorNotice(
            'Não foi possível carregar os medicamentos mais procurados. '
            'Detalhe: ${state.popularMedicinesError}',
            Colors.orange,
          ),

        if (state.periodicStatsError != null &&
            state.periodicStatsError!.trim().isNotEmpty)
          _buildErrorNotice(
            'Não foi possível carregar as estatísticas por período. '
            'Detalhe: ${state.periodicStatsError}',
            Colors.orange,
          ),

        Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              _buildKpiChip('Trial (3M)', state.trialCount, Colors.blue),
              const SizedBox(width: 8),
              _buildKpiChip('Ativos', state.activeCount, Colors.green),
              const SizedBox(width: 8),
              _buildKpiChip(
                'Expirados',
                state.expiredCount,
                Colors.amber.shade800,
              ),
              const SizedBox(width: 8),
              _buildKpiChip('Bloqueados', state.blockedCount, Colors.red),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          child: Column(
            children: [
              TextField(
                decoration: InputDecoration(
                  hintText:
                      'Pesquisar farmácia por nome ou província...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
                onChanged: (val) {
                  setState(() => _searchQuery = val);
                },
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: const Text('Todos'),
                      selected: _selectedFilter == 'Todos',
                      onSelected: (_) {
                        setState(() => _selectedFilter = 'Todos');
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Trial Gratuito (3M)'),
                      selected: _selectedFilter == 'trial',
                      onSelected: (_) {
                        setState(() => _selectedFilter = 'trial');
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Ativos (15.000 Kz)'),
                      selected: _selectedFilter == 'active',
                      onSelected: (_) {
                        setState(() => _selectedFilter = 'active');
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Expirados'),
                      selected: _selectedFilter == 'expired',
                      onSelected: (_) {
                        setState(() => _selectedFilter = 'expired');
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Bloqueados'),
                      selected: _selectedFilter == 'blocked',
                      onSelected: (_) {
                        setState(() => _selectedFilter = 'blocked');
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Text(
                state.pharmacies.isEmpty
                    ? 'Não existem farmácias registadas.'
                    : 'Não foram encontradas farmácias.',
              ),
            ),
          )
        else
          ...filtered.map((pharm) {
            return Card(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: _getStatusColor(
                      pharm.subscriptionStatus,
                    ).withValues(alpha: 0.15),
                    child: Icon(
                      _getStatusIcon(pharm.subscriptionStatus),
                      color: _getStatusColor(pharm.subscriptionStatus),
                    ),
                  ),
                  title: Text(
                    pharm.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${pharm.province} • ${pharm.district}'),
                      if (pharm.subscriptionStatus == 'trial')
                        Text(
                          'Trial de 3 Meses: Restam '
                          '${pharm.daysLeftInTrial} dias',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.blue,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      else if (pharm.subscriptionStatus == 'active')
                        Text(
                          'Próximo Pagamento: em '
                          '${pharm.daysUntilPaymentDue} dias '
                          '(15.000 Kz/mês)',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.green,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      else
                        const Text(
                          'Subscrição Expirada / Acesso Suspenso',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.red,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      _buildPharmacySalesSummary(state, pharm),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _getStatusColor(
                            pharm.subscriptionStatus,
                          ).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _getStatusLabel(pharm.subscriptionStatus),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _getStatusColor(
                              pharm.subscriptionStatus,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.edit_note_rounded,
                          color: AppColors.primary,
                        ),
                        tooltip: 'Gerir Subscrição',
                        onPressed: () {
                          _showChangeStatusDialog(pharm);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildErrorNotice(String message, MaterialColor color) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.shade200),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: color.shade900,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: color.shade900,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SEPARADOR PAGAMENTOS
  // ============================================================

  Widget _buildPaymentsTab(AdminSubscriptionState state) {
    if (state.isLoading && state.payments.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.payments.isEmpty) {
      return const Center(
        child: Text(
          'Nenhum comprovativo de pagamento registado.',
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: state.payments.length,
      itemBuilder: (context, index) {
        final pay = state.payments[index];
        final isPending = pay.status == 'pending';
        final isApproved = pay.status == 'approved';

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        pay.pharmacyName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Chip(
                      label: Text(
                        isApproved
                            ? 'Aprovado'
                            : (isPending ? 'Pendente' : 'Rejeitado'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                      backgroundColor: isApproved
                          ? Colors.green
                          : (isPending ? Colors.amber.shade900 : Colors.red),
                    ),
                  ],
                ),
                Text(
                  'Valor: ${pay.amount.toInt()} Kz (Mensalidade)',
                  style: const TextStyle(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('Método: ${pay.paymentMethod}'),
                Text('Referência: ${pay.referenceNumber ?? 'N/A'}'),
                if (pay.notes != null)
                  Text(
                    'Obs: ${pay.notes}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                const SizedBox(height: 12),
                if (isPending)
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.fact_check_rounded),
                      label: const Text('Analisar & Aprovar Pagamento'),
                      onPressed: () => _showProofDialog(pay),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // INDICADORES DE SUBSCRIÇÃO
  // ============================================================

  Widget _buildKpiChip(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: 8,
          horizontal: 4,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.bold,
                color: color.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'active':
        return Colors.green;
      case 'trial':
        return Colors.blue;
      case 'expired':
        return Colors.amber.shade900;
      case 'blocked':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'active':
        return Icons.verified_rounded;
      case 'trial':
        return Icons.timer_rounded;
      case 'expired':
        return Icons.warning_rounded;
      case 'blocked':
        return Icons.lock_rounded;
      default:
        return Icons.help_outline;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'active':
        return 'Ativo';
      case 'trial':
        return 'Trial 3M';
      case 'expired':
        return 'Expirado';
      case 'blocked':
        return 'Bloqueado';
      default:
        return status;
    }
  }
}
