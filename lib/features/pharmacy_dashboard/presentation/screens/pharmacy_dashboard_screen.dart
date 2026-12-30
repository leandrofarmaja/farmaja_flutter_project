import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/farclik_type.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../medicines/domain/medicine_model.dart';
import '../../../reservations/domain/reservation_model.dart';
import '../providers/pharmacy_dashboard_provider.dart';
import 'pharmacy_profile_screen.dart';
import '../widgets/add_edit_medicine_dialog.dart';
import '../widgets/qr_scanner_dialog.dart';
import '../widgets/prescription_review_dialog.dart';
import '../widgets/subscription_payment_dialog.dart';

// ---------------------------------------------------------------------------
// Recursos gráficos
// ---------------------------------------------------------------------------

const String _kHeroPhoto = 'assets/images/farmacia_destaquec.jpg';
const String _kHealthIllustration = 'assets/images/Ilustração_3d_saude.jpg';
const String _kProfessional = 'assets/images/esmy_foto.jpg';

// ---------------------------------------------------------------------------
// Dicionário oficial de ícones
// ---------------------------------------------------------------------------

const Color _kOrange = Color(0xFFF97316);
final Color _kBlue = Colors.blue.shade700;
const Color _kGreen = AppColors.primary;

/// Animação de entrada em cascata (fade + subida suave).
extension _Cascade on Widget {
  Widget cascade(int index, {int stepMs = 60}) {
    return Animate(
      delay: (stepMs * math.min(index, 8)).ms,
      effects: const [
        FadeEffect(
          duration: Duration(milliseconds: 380),
          curve: Curves.easeOut,
        ),
        SlideEffect(
          begin: Offset(0, 0.08),
          end: Offset.zero,
          duration: Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        ),
      ],
      child: this,
    );
  }
}

class PharmacyDashboardScreen extends ConsumerStatefulWidget {
  const PharmacyDashboardScreen({super.key});

  @override
  ConsumerState<PharmacyDashboardScreen> createState() =>
      _PharmacyDashboardScreenState();
}

class _PharmacyDashboardScreenState
    extends ConsumerState<PharmacyDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  String _searchQuery = '';
  int _searchClearCount = 0;
  String _selectedStatsPeriod = 'Dia';
  bool _isSigningOut = false;

  int _lastTabIndex = 0;

  final Set<String> _processingReservations = {};

  @override
  void initState() {
    super.initState();

    _tabController = TabController(length: 5, vsync: this);
    _tabController.addListener(_handleTabChange);

  }

  void _handleTabChange() {
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == _lastTabIndex) return;

    final newIndex = _tabController.index;

    if (!mounted) return;

    setState(() {
      _lastTabIndex = newIndex;
    });

    if (newIndex == 2) {
      ref
          .read(pharmacyDashboardProvider.notifier)
          .markReservationNotificationsAsRead();
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(message),
          backgroundColor:
              isError ? Colors.red.shade700 : AppColors.primary,
        ),
      );
  }

  Future<void> _confirmAndSignOut() async {
    if (_isSigningOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: const Text('Terminar sessão?'),
        content: const Text(
          'Queres sair da conta desta farmácia neste dispositivo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Terminar sessão'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isSigningOut = true);

    try {
      await ref.read(authProvider.notifier).logout();

      if (!mounted) return;

      final authState = ref.read(authProvider);

      if (authState.user == null) {
        context.go('/login');
      } else {
        _showMessage(
          authState.error ??
              'Não foi possível terminar a sessão. Tenta novamente.',
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        _showMessage(
          'Não foi possível terminar a sessão. Tenta novamente. Detalhe: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }

  Future<bool> _runOperation(
    Future<dynamic> Function() operation, {
    required String successMessage,
    required String failureMessage,
  }) async {
    try {
      final result = await operation();

      if (!mounted) return false;

      final success = result == true ||
          (result is String && result.trim().isNotEmpty);

      if (success) {
        _showMessage(successMessage);
        return true;
      }

      _showMessage(failureMessage, isError: true);
      return false;
    } catch (e) {
      if (mounted) {
        _showMessage('$failureMessage Detalhe: $e', isError: true);
      }
      return false;
    }
  }

  void _showAddEditMedicineModal([MedicineModel? medicine]) {
    final state = ref.read(pharmacyDashboardProvider);

    if (state.isBlockedOrExpired) {
      _showBlockedDialog();
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AddEditMedicineDialog(
        medicine: medicine,
        onSave: (updated, image) async {
          final success = medicine == null
              ? await ref
                  .read(pharmacyDashboardProvider.notifier)
                  .addMedicine(updated, image: image)
              : await ref
                  .read(pharmacyDashboardProvider.notifier)
                  .updateMedicine(updated, image: image);

          if (!mounted) return;

          if (!success) {
            throw Exception(
              'Não foi possível guardar o medicamento. '
              'Verifica os dados e as permissões.',
            );
          }

          _showMessage(
            medicine == null
                ? 'Medicamento adicionado com sucesso.'
                : 'Medicamento actualizado com sucesso.',
          );
        },
      ),
    );
  }

  Future<void> _showQrScannerModal() async {
    final state = ref.read(pharmacyDashboardProvider);

    if (state.isBlockedOrExpired) {
      _showBlockedDialog();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => QrScannerDialog(
        onValidateCode: (code) async {
          return await ref
              .read(pharmacyDashboardProvider.notifier)
              .validateQrCode(code);
        },
      ),
    );

    if (!mounted) return;

    await ref.read(pharmacyDashboardProvider.notifier).loadDashboardData();
  }

  /// A renovação antecipada só fica disponível nos últimos 10 dias
  /// do período experimental ou da subscrição paga.
  /// Farmácias expiradas/bloqueadas mantêm o fluxo de regularização existente.
  bool _canSubmitRenewal(PharmacyDashboardState state) {
    final pharmacy = state.pharmacyDetails;
    if (pharmacy == null) return false;

    final status = pharmacy.subscriptionStatus.trim().toLowerCase();
    if (status == 'trial') {
      final renewalWindowStart =
          DateTime.now().add(const Duration(days: 10));
      return !pharmacy.trialEndsAt.isAfter(renewalWindowStart);
    }

    if (status == 'active') {
      final renewalWindowStart =
          DateTime.now().add(const Duration(days: 10));
      return !pharmacy.paymentDueDate.isAfter(renewalWindowStart);
    }

    return status == 'expired' || status == 'blocked';
  }

  void _showPaymentModal() {
    final dashboardState = ref.read(pharmacyDashboardProvider);
    final pharmacy = dashboardState.pharmacyDetails;

    if (!_canSubmitRenewal(dashboardState)) {
      _showMessage(
        'A renovação antecipada ficará disponível apenas nos últimos '
        '10 dias da subscrição.',
        isError: true,
      );
      return;
    }

    if (pharmacy == null) {
      _showMessage(
        'Não foi possível identificar a farmácia.',
        isError: true,
      );
      return;
    }

    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => SubscriptionPaymentDialog(
        monthlyFee: pharmacy.monthlyFee,
        onSubmit: ({
          required paymentMethod,
          required referenceNumber,
          required periodMonths,
          required proofBytes,
          required proofFileName,
          notes,
        }) async {
          return await ref
              .read(pharmacyDashboardProvider.notifier)
              .submitPaymentProof(
                paymentMethod: paymentMethod,
                referenceNumber: referenceNumber,
                periodMonths: periodMonths,
                proofBytes: proofBytes,
                proofFileName: proofFileName,
                notes: notes,
              );
        },
      ),
    );
  }

  void _showBlockedDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.lock_rounded,
          size: 48,
          color: Colors.red,
        ),
        title: Text(
          'Acesso bloqueado',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.bold,
          ),
        ),
        content: const Text(
          'A subscrição desta farmácia está expirada ou bloqueada. '
          'Consulta o estado da conta antes de efectuar um pagamento.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.upload_file_rounded),
            label: const Text('Enviar comprovativo'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _showPaymentModal();
            },
          ),
        ],
      ),
    );
  }

  /// Confirma o pagamento recebido pela farmácia.
  ///
  /// O botão só activa depois do QR Code e da confirmação do cliente.
  Future<void> _confirmPharmacyPayment(ReservationModel reservation) async {
    final reservationId = reservation.id.trim();
    final status = reservation.status.trim().toLowerCase();

    if (reservationId.isEmpty ||
        _processingReservations.contains(reservationId)) {
      return;
    }

    final qrWasValidated = reservation.qrValidadoEm != null;
    final isExpired =
        (status == 'expirada' || status == 'expired') && !qrWasValidated;
    final isCancelled = status == 'cancelada' ||
        status == 'cancelado' ||
        status == 'cancelled' ||
        status == 'canceled';
    final isDelivered = status == 'levantada' ||
        status == 'entregue' ||
        status == 'resgatado' ||
        status == 'completed';

    if (isExpired || isCancelled || isDelivered) {
      _showMessage(
        'Não é possível confirmar o pagamento de uma reserva expirada, cancelada ou concluída.',
        isError: true,
      );
      return;
    }

    if (reservation.clienteConfirmouPagamentoEm == null ||
        reservation.qrValidadoEm == null) {
      _showMessage(
        'Antes de confirmar o pagamento, o cliente deve confirmar a operação e o QR Code deve estar validado.',
        isError: true,
      );
      return;
    }

    final alreadyConfirmed =
        reservation.farmaciaConfirmouPagamentoEm != null;

    if (alreadyConfirmed) {
      _showMessage('A farmácia já confirmou este pagamento.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.payments_rounded,
          color: AppColors.primary,
          size: 40,
        ),
        title: const Text('Confirmar pagamento'),
        content: const Text(
          'Confirma apenas se recebeste efectivamente o pagamento '
          'do cliente. Esta confirmação será registada separadamente '
          'da confirmação do cliente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmar pagamento'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _processingReservations.add(reservationId));

    try {
      // 1. Confirmação do pagamento.
      final ReservationModel updatedReservation;

      try {
        updatedReservation = await ref
            .read(pharmacyDashboardProvider.notifier)
            .confirmarPagamentoComoFarmacia(
              reservationId: reservationId,
            );

        if (updatedReservation.farmaciaConfirmouPagamentoEm == null) {
          throw Exception(
            'O servidor não confirmou o registo do pagamento pela farmácia.',
          );
        }
      } catch (e) {
        _showMessage(
          'Não foi possível confirmar o pagamento. Detalhe: $e',
          isError: true,
        );
        return;
      }

      if (!mounted) return;

      // 2. Actualização do painel. O pagamento já está registado.
      var refreshFailed = false;
      var refreshPending = false;

      try {
        await ref
            .read(pharmacyDashboardProvider.notifier)
            .loadDashboardData(silent: true)
            .timeout(const Duration(seconds: 25));

        if (!mounted) return;

        final refreshedState = ref.read(pharmacyDashboardProvider);
        refreshFailed = refreshedState.error != null &&
            refreshedState.error!.trim().isNotEmpty;
      } on TimeoutException {
        refreshPending = true;
      } catch (_) {
        refreshFailed = true;
      }

      if (!mounted) return;

      if (refreshPending) {
        _showMessage(
          'Pagamento confirmado. A actualização do painel ainda está em curso.',
        );
      } else if (refreshFailed) {
        _showMessage(
          'Pagamento confirmado, mas não foi possível actualizar o painel. '
          'Actualiza os dados para ver o estado mais recente.',
          isError: true,
        );
      } else if (updatedReservation.clienteConfirmouPagamentoEm == null) {
        _showMessage(
          'Pagamento confirmado pela farmácia. '
          'A aguardar confirmação do cliente.',
        );
      } else {
        _showMessage(
          'Pagamento confirmado por ambas as partes. '
          'Já podes confirmar a entrega após validar o QR Code.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _processingReservations.remove(reservationId));
      }
    }
  }

  Future<void> _confirmPhysicalDelivery(ReservationModel reservation) async {
    final reservationId = reservation.id.trim();

    if (reservationId.isEmpty || _processingReservations.contains(reservationId)) return;

    final status = reservation.status.trim().toLowerCase();
    final paymentConfirmed =
        reservation.clienteConfirmouPagamentoEm != null &&
        reservation.farmaciaConfirmouPagamentoEm != null;
    final qrValidated = reservation.qrValidadoEm != null;

    if (status != 'pago' && status != 'paid') {
      _showMessage('A reserva ainda não está no estado de pagamento confirmado.', isError: true);
      return;
    }
    if (!paymentConfirmed || !qrValidated) {
      _showMessage('É necessário confirmar o pagamento por ambas as partes e validar o QR Code.', isError: true);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.inventory_2_rounded,
          color: AppColors.primary,
          size: 40,
        ),
        title: const Text('Confirmar entrega'),
        content: const Text(
          'Confirma apenas se o medicamento já foi entregue fisicamente '
          'ao cliente. Esta operação concluirá a reserva.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmar entrega'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _processingReservations.add(reservationId));

    try {
      await ref
          .read(pharmacyDashboardProvider.notifier)
          .confirmarLevantamento(reservationId);

      if (!mounted) return;

      await ref
          .read(pharmacyDashboardProvider.notifier)
          .loadDashboardData(silent: true);

      if (!mounted) return;

      final refreshedMatches = ref.read(pharmacyDashboardProvider).reservations
          .where((item) => item.id == reservationId);
      final refreshed = refreshedMatches.isEmpty ? null : refreshedMatches.first;
      if (refreshed == null ||
          refreshed.status.trim().toLowerCase() != 'levantada' ||
          refreshed.clienteConfirmouPagamentoEm == null ||
          refreshed.farmaciaConfirmouPagamentoEm == null) {
        _showMessage(
          'O pedido foi enviado, mas o painel ainda não confirmou o levantamento. Actualiza os dados antes de repetir a operação.',
          isError: true,
        );
        return;
      }

      _showMessage('Entrega confirmada e reserva concluída.');
    } catch (e) {
      if (mounted) {
        _showMessage(
          'Não foi possível confirmar a entrega. Detalhe: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _processingReservations.remove(reservationId));
      }
    }
  }

  // -------------------------------------------------------------------------
  // Componentes visuais partilhados
  // -------------------------------------------------------------------------

  Widget _countBadge(int count, {required Widget child}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (count > 0)
          Positioned(
            right: -11,
            top: -7,
            child: Container(
              constraints: const BoxConstraints(
                minWidth: 18,
                minHeight: 18,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: Colors.red.shade700,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              alignment: Alignment.center,
              child: Text(
                count > 99 ? '99+' : '$count',
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildReservationsTabIcon(int unreadCount) {
    return _countBadge(
      unreadCount,
      child: const Icon(Iconsax.calendar_tick),
    );
  }

  /// Estado vazio com a ilustração 3D. Se o ficheiro faltar, mostra só o texto.
  Widget _buildEmptyState(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              _kHealthIllustration,
              height: 150,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox.shrink(),
            ).cascade(0),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w600,
              ),
            ).cascade(1),
          ],
        ),
      ),
    );
  }

  /// Cabeçalho com fotografia, profissional e nome da farmácia.
  Widget _buildHero(PharmacyDashboardState state) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 172,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              _kHeroPhoto,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primaryDark,
                      AppColors.primary,
                    ],
                  ),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    AppColors.primaryDark.withValues(alpha: 0.92),
                    AppColors.primaryDark.withValues(alpha: 0.35),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              height: 160,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Colors.transparent,
                    Colors.black,
                  ],
                  stops: [0.0, 0.45],
                ).createShader(rect),
                child: Image.asset(
                  _kProfessional,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomRight,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: 0.62,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Iconsax.shop,
                          color: _kGreen,
                          size: 20,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        state.activePharmacyName ?? 'Painel da Farmácia',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Subscrição: ${_getSubscriptionStatusBadge(state)}',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pharmacyDashboardProvider);

    final base = Theme.of(context);
    final theme = base.copyWith(
      textTheme: GoogleFonts.plusJakartaSansTextTheme(base.textTheme),
      primaryTextTheme:
          GoogleFonts.plusJakartaSansTextTheme(base.primaryTextTheme),
    );

    return Theme(
      data: theme,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                state.activePharmacyName ?? 'Painel da Farmácia',
                style: FarclikType.title.copyWith(fontSize: 16),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Subscrição: ${_getSubscriptionStatusBadge(state)}',
                style: FarclikType.caption.copyWith(fontSize: 11.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Notificações de reservas',
              icon: _countBadge(
                state.unreadReservationsCount,
                child: const Icon(LucideIcons.bell),
              ),
              onPressed: () => _tabController.animateTo(2),
            ),
            IconButton(
              icon: _isSigningOut
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.logout_rounded,
                      color: AppColors.primary,
                    ),
              tooltip: 'Terminar sessão',
              onPressed: _isSigningOut ? null : _confirmAndSignOut,
            ),
            IconButton(
              icon: const Icon(
                Icons.qr_code_scanner_rounded,
                color: AppColors.primary,
              ),
              tooltip: 'Validar código de levantamento',
              onPressed: _showQrScannerModal,
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Actualizar dados',
              onPressed: () {
                ref
                    .read(pharmacyDashboardProvider.notifier)
                    .loadDashboardData(silent: true);
              },
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: AppColors.primary,
            unselectedLabelColor: Colors.grey,
            indicatorColor: AppColors.primary,
            labelStyle: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
            unselectedLabelStyle: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
            ),
            tabs: [
              const Tab(
                icon: Icon(LucideIcons.activity),
                text: 'Estatísticas',
              ),
              const Tab(
                icon: Icon(LucideIcons.pill),
                text: 'Medicamentos',
              ),
              Tab(
                icon: _buildReservationsTabIcon(
                  state.unreadReservationsCount,
                ),
                text: 'Reservas',
              ),
              const Tab(
                icon: Icon(Iconsax.document_text),
                text: 'Receitas',
              ),
              const Tab(
                icon: Icon(Iconsax.shop),
                text: 'Perfil',
              ),
            ],
          ),
        ),
        body: (state.isLoading && state.pharmacyDetails == null)
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (state.isLoading)
                    const LinearProgressIndicator(minHeight: 3),
                  Expanded(child: _buildDashboardBody(state)),
                ],
              ),
        floatingActionButton:
            (state.isLoading && state.pharmacyDetails == null) ||
                    state.isBlockedOrExpired ||
                    _tabController.index != 1
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => _showAddEditMedicineModal(),
                    backgroundColor: AppColors.primary,
                    icon: const Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                    ),
                    label: Text(
                      'Novo Medicamento',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ).animate().fadeIn(delay: 500.ms).scale(
                        begin: const Offset(0.85, 0.85),
                        curve: Curves.easeOutBack,
                      ),
      ),
    );
  }

  Widget _buildDashboardBody(PharmacyDashboardState state) {
    final hasError = state.error != null && state.error!.trim().isNotEmpty;

    // Ecrã de erro completo só quando não há dados para mostrar.
    if (hasError && state.pharmacyDetails == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 56,
                color: Colors.red,
              ).cascade(0),
              const SizedBox(height: 12),
              Text(
                'Não foi possível carregar o painel',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ).cascade(1),
              const SizedBox(height: 8),
              Text(state.error!, textAlign: TextAlign.center).cascade(2),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  ref
                      .read(pharmacyDashboardProvider.notifier)
                      .loadDashboardData();
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar novamente'),
              ).cascade(3),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (hasError)
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 96),
            color: Colors.red.shade50,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SingleChildScrollView(
              child: Text(
                state.error!,
                style: TextStyle(color: Colors.red.shade900, fontSize: 12),
              ),
            ),
          ),
        _buildSubscriptionBanner(state),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              if (state.isBlockedOrExpired)
                _buildBlockedOverlay()
              else
                _buildStatsTab(state),
              if (state.isBlockedOrExpired)
                _buildBlockedOverlay()
              else
                _buildMedicinesTab(state),
              if (state.isBlockedOrExpired)
                _buildBlockedOverlay()
              else
                _buildReservationsTab(state),
              if (state.isBlockedOrExpired)
                _buildBlockedOverlay()
              else
                _buildPrescriptionsTab(state),
              const PharmacyProfileScreen(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSubscriptionBanner(PharmacyDashboardState state) {
    final status = state.pharmacyDetails?.subscriptionStatus ?? 'trial';

    if (status == 'trial') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
        color: Colors.blue.shade50,
        child: Row(
          children: [
            const Icon(Iconsax.clock, color: _kOrange),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Período experimental: ${state.daysLeftInTrial} dias restantes',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      letterSpacing: -0.1,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  Text(
                    'Confirma as condições da subscrição antes de efectuar pagamentos.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: FarclikType.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (_canSubmitRenewal(state))
              TextButton(
                onPressed: _showPaymentModal,
                child: const Text('Renovar'),
              )
            else
              const Text(
                'Renovação nos últimos 10 dias',
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryDark,
                ),
              ),
          ],
        ),
      ).animate().fadeIn(duration: 300.ms).slideY(begin: -0.3, end: 0);
    }

    if (status == 'active') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 8,
        ),
        color: Colors.green.shade50,
        child: Row(
          children: [
            const Icon(Icons.verified_rounded, color: Colors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Subscrição activa • Próximo pagamento em '
                '${state.daysUntilPaymentDue} dias',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Colors.green,
                ),
              ),
            ),
            if (_canSubmitRenewal(state))
              OutlinedButton(
                onPressed: _showPaymentModal,
                child: const Text('Renovar'),
              )
            else
              const Text(
                'Disponível nos últimos 10 dias',
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.green,
                ),
              ),
          ],
        ),
      ).animate().fadeIn(duration: 300.ms).slideY(begin: -0.3, end: 0);
    }

    return const SizedBox.shrink();
  }

  Widget _buildBlockedOverlay() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      color: Colors.red.shade50.withValues(alpha: 0.5),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.lock_clock_rounded,
              size: 64,
              color: Colors.red,
            ).cascade(0),
            const SizedBox(height: 16),
            Text(
              'Acesso ao painel suspenso',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Colors.red,
              ),
            ).cascade(1),
            const SizedBox(height: 8),
            Text(
              'O acesso à gestão está bloqueado. '
              'Contacta o administrador para confirmar o estado da conta.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: Colors.black87,
              ),
            ).cascade(2),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Enviar comprovativo'),
              onPressed: _showPaymentModal,
            ).cascade(3),
          ],
        ),
      ),
    );
  }

  String _getSubscriptionStatusBadge(
    PharmacyDashboardState state,
  ) {
    final status =
        state.pharmacyDetails?.subscriptionStatus.trim().toLowerCase() ??
            'unknown';

    if (status == 'trial') {
      return 'Período experimental (${state.daysLeftInTrial}d)';
    }
    if (status == 'active') return 'Activa';
    if (status == 'expired') return 'Expirada';
    if (status == 'blocked') return 'Bloqueada';

    return 'Estado não confirmado';
  }

  // -------------------------------------------------------------------------
  // Estados das reservas
  // -------------------------------------------------------------------------

  String _getReservationStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'levantada':
      case 'resgatado':
      case 'entregue':
        return 'Levantada';

      case 'pago':
      case 'paid':
        return 'Pago';

      case 'expirada':
      case 'expired':
        return 'Expirada';

      case 'cancelada':
      case 'cancelado':
      case 'cancelled':
      case 'canceled':
        return 'Cancelada';

      case 'completed':
        return 'Concluída';

      case 'aguardando confirmação':
      case 'aguardando confirmacao':
      case 'pending':
      case 'active':
        return 'Aguardando confirmação';

      default:
        return 'Aguardando confirmação';
    }
  }

  /// Uma venda só é concluída quando a reserva foi levantada e
  /// cliente e farmácia confirmaram o pagamento.
  bool _isCompleted(ReservationModel reservation) {
    return reservation.status.trim().toLowerCase() == 'levantada' &&
        reservation.clienteConfirmouPagamentoEm != null &&
        reservation.farmaciaConfirmouPagamentoEm != null;
  }

  /// Converte a data da reserva de forma segura.
  /// Datas inválidas são ignoradas nas estatísticas.
  DateTime? getReservationDate(ReservationModel reservation) {
    try {
      return DateTime.parse(reservation.reservationDate).toLocal();
    } catch (_) {
      return null;
    }
  }

  DateTime _getStatsPeriodStart(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);

    switch (_selectedStatsPeriod) {
      case 'Semana':
        return today.subtract(Duration(days: today.weekday - 1));
      case 'Mês':
        return DateTime(now.year, now.month, 1);
      case 'Dia':
      default:
        return today;
    }
  }

  DateTime _getStatsPeriodEnd(DateTime start) {
    switch (_selectedStatsPeriod) {
      case 'Semana':
        return start.add(const Duration(days: 7));
      case 'Mês':
        return DateTime(start.year, start.month + 1, 1);
      case 'Dia':
      default:
        return start.add(const Duration(days: 1));
    }
  }

  // -------------------------------------------------------------------------
  // Estatísticas
  // -------------------------------------------------------------------------

  Widget _buildStatsTab(PharmacyDashboardState state) {
    final now = DateTime.now();
    final periodStart = _getStatsPeriodStart(now);
    final periodEnd = _getStatsPeriodEnd(periodStart);

    // Só são contabilizadas vendas levantadas com ambas as confirmações.
    // Limitação do modelo actual: não existe timestamp de levantamento.
    // Por isso, o período usa a data da reserva e não deve ser interpretado
    // como data exacta da conclusão da venda.
    final registeredSalesInPeriod = state.reservations.where((reservation) {
      if (!_isCompleted(reservation)) return false;

      final reservationDate = getReservationDate(reservation);

      if (reservationDate == null) return false;

      return !reservationDate.isBefore(periodStart) &&
          reservationDate.isBefore(periodEnd);
    }).toList();

    final revenueInPeriod = registeredSalesInPeriod.fold<double>(
      0,
      (total, reservation) => total + reservation.totalPriceKz,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHero(state).cascade(0),
          const SizedBox(height: 20),
          Text(
            'Visão geral do desempenho',
            style: FarclikType.h2,
          ).cascade(1),
          const SizedBox(height: 8),
          const Text(
            'Nota: o período é calculado pela data de criação da reserva. O modelo actual não disponibiliza a data exacta do levantamento.',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Dia', label: Text('Dia')),
              ButtonSegment(value: 'Semana', label: Text('Semana')),
              ButtonSegment(value: 'Mês', label: Text('Mês')),
            ],
            selected: {_selectedStatsPeriod},
            onSelectionChanged: (selection) {
              setState(() {
                _selectedStatsPeriod = selection.first;
              });
            },
          ).cascade(2),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount:
                MediaQuery.of(context).size.width > 600 ? 4 : 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildStatCard(
                title: 'Valor das vendas concluídas',
                value: '${revenueInPeriod.toInt()} Kz',
                icon: Icons.payments_rounded,
                color: Colors.green.shade700,
                bgColor: Colors.green.shade50,
              ).cascade(3),
              _buildStatCard(
                title: 'Vendas concluídas',
                value: '${registeredSalesInPeriod.length}',
                icon: Iconsax.calendar_tick,
                color: _kGreen,
                bgColor: Colors.green.shade50,
              ).cascade(4),
              _buildStatCard(
                title: 'Itens em stock',
                value: '${state.totalStockItems}',
                icon: LucideIcons.pill,
                color: _kBlue,
                bgColor: Colors.blue.shade50,
              ).cascade(5),
            ],
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  AppColors.primaryDark,
                  AppColors.primary,
                ],
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.qr_code_2_rounded,
                  color: Colors.white,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Validar código de levantamento',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Confirma o código antes de entregar o medicamento.',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: _showQrScannerModal,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primaryDark,
                  ),
                  child: const Text('Validar'),
                ),
              ],
            ),
          ).cascade(6),
          const SizedBox(height: 24),
          Text(
            'Actividade recente',
            style: FarclikType.h2,
          ).cascade(7),
          const SizedBox(height: 8),
          if (state.reservations.isEmpty)
            SizedBox(
              width: double.infinity,
              child: _buildEmptyState(
                state.reservationsLoadFailed
                    ? 'Não foi possível carregar as reservas.'
                    : 'Ainda não existem reservas para apresentar.',
              ),
            )
          else
            ...state.reservations.take(3).toList().asMap().entries.map((entry) {
              final reservation = entry.value;
              final label = _getReservationStatusLabel(reservation.status);
              final completed = _isCompleted(reservation);
              final paid = label == 'Pago';
              final expired = label == 'Expirada';

              final cancelled = label == 'Cancelada';
              final delivered = label == 'Levantada' ||
                  label == 'Entregue' ||
                  label == 'Concluída';

              final color = completed || paid || delivered
                  ? Colors.green
                  : expired || cancelled
                      ? Colors.red
                      : AppColors.primary;

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.12),
                    child: Icon(
                      completed || delivered
                          ? Icons.check
                          : cancelled
                              ? Icons.cancel_outlined
                          : paid
                              ? Icons.payments
                              : expired
                                  ? Icons.timer_off
                                  : Iconsax.calendar_tick,
                      color: color,
                    ),
                  ),
                  title: Text(
                    reservation.medicineName,
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    'Código: ${reservation.pickupCode} • '
                    '${reservation.totalPriceKz.toInt()} Kz',
                  ),
                  trailing: Text(
                    label,
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
              ).cascade(8 + entry.key);
            }),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    required Color bgColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const Spacer(),
          Text(
            value,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              color: color.withValues(alpha: 0.8),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReservationsTab(PharmacyDashboardState state) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Validar código de levantamento'),
              onPressed: _showQrScannerModal,
            ),
          ).cascade(0),
        ),
        Expanded(
          child: state.reservations.isEmpty
              ? _buildEmptyState(
                  state.reservationsLoadFailed
                      ? 'Não foi possível carregar as reservas. '
                          'Actualiza os dados para tentar novamente.'
                      : 'Ainda não existem reservas.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  itemCount: state.reservations.length,
                  itemBuilder: (context, index) {
                    final reservation = state.reservations[index];

                    final rawStatus =
                        reservation.status.trim().toLowerCase();

                    final label = _getReservationStatusLabel(
                      reservation.status,
                    );

                    final completed = _isCompleted(reservation);
                    final paid = rawStatus == 'pago' ||
                        rawStatus == 'paid';
                    final expired = label == 'Expirada';
                    final cancelled = label == 'Cancelada';
                    final delivered = label == 'Levantada' ||
                        label == 'Entregue' ||
                        label == 'Concluída';

                    final qrValidated =
                        reservation.qrValidadoEm != null;
                    // Uma reserva com QR validado continua operacional,
                    // mesmo que o prazo inicial já tenha terminado.
                    final operationallyExpired = expired && !qrValidated;
                    final displayLabel = operationallyExpired
                        ? label
                        : (expired && qrValidated
                            ? 'QR validado — em conclusão'
                            : label);

                    final clientConfirmed =
                        reservation.clienteConfirmouPagamentoEm != null;

                    final pharmacyConfirmed =
                        reservation.farmaciaConfirmouPagamentoEm != null;

                    // O botão aparece em todas as reservas por confirmar.
                    // Activo depois do QR Code e da confirmação do cliente.
                    final canConfirmPharmacyPayment =
                        (rawStatus == 'aguardando confirmação' ||
                            rawStatus == 'aguardando confirmacao' ||
                            rawStatus == 'pending' ||
                            rawStatus == 'active' ||
                            paid) &&
                        !pharmacyConfirmed &&
                        !completed &&
                        !operationallyExpired &&
                        !cancelled;

                    // A entrega exige pagamento confirmado por ambas
                    // as partes e validação do QR Code.
                    final canConfirmDelivery =
                        paid &&
                        qrValidated &&
                        clientConfirmed &&
                        pharmacyConfirmed &&
                        !operationallyExpired &&
                        !completed;

                    final isProcessing =
                        _processingReservations.contains(reservation.id);

                    final statusColor = completed || paid || delivered
                        ? Colors.green
                        : operationallyExpired || cancelled
                            ? Colors.red
                            : Colors.amber.shade800;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    reservation.medicineName,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    displayLabel,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('Código: ${reservation.pickupCode}'),
                            Text(
                              'Preço: ${reservation.totalPriceKz.toInt()} Kz',
                            ),
                            const SizedBox(height: 2),

                            if (!operationallyExpired && !cancelled && !delivered && !qrValidated)
                              const Row(
                                children: [
                                  Icon(
                                    Iconsax.clock,
                                    size: 16,
                                    color: _kOrange,
                                  ),
                                  SizedBox(width: 6),
                                  Text('Prazo de levantamento: 2 horas'),
                                ],
                              ),

                            if (!operationallyExpired && !cancelled) ...[
                              const Divider(height: 20),
                              Row(
                                children: [
                                  Icon(
                                    qrValidated
                                        ? Icons.qr_code_rounded
                                        : Icons.qr_code_2_rounded,
                                    size: 17,
                                    color: qrValidated
                                        ? Colors.green.shade700
                                        : Colors.orange.shade800,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'QR Code: ${qrValidated ? "Validado — código confirmado" : "Pendente"}',
                                      style: GoogleFonts.plusJakartaSans(
                                        color: qrValidated
                                            ? Colors.green.shade700
                                            : Colors.orange.shade800,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),

                              // Confirmações independentes do pagamento.
                              Row(
                                children: [
                                  Icon(
                                    clientConfirmed
                                        ? Icons.check_circle
                                        : Icons.pending_outlined,
                                    size: 17,
                                    color: clientConfirmed
                                        ? Colors.green
                                        : Colors.orange,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      clientConfirmed
                                          ? 'Pagamento confirmado pelo cliente'
                                          : 'A aguardar confirmação do cliente',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Icon(
                                    pharmacyConfirmed
                                        ? Icons.check_circle
                                        : Icons.pending_outlined,
                                    size: 17,
                                    color: pharmacyConfirmed
                                        ? Colors.green
                                        : Colors.orange,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      pharmacyConfirmed
                                          ? 'Pagamento confirmado pela farmácia'
                                          : 'A aguardar confirmação da farmácia',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],

                            if (isProcessing) ...[
                              const SizedBox(height: 12),
                              const LinearProgressIndicator(),
                            ] else if (canConfirmPharmacyPayment) ...[
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  icon: const Icon(Icons.payments_rounded),
                                  label: const Text(
                                    'Confirmar pagamento pela farmácia',
                                  ),
                                  onPressed: qrValidated && clientConfirmed
                                      ? () => _confirmPharmacyPayment(
                                            reservation,
                                          )
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                qrValidated && clientConfirmed
                                    ? 'Confirma apenas depois de receberes '
                                        'efectivamente o pagamento.'
                                    : 'Activa depois de ler o QR Code e de o '
                                        'cliente confirmar o pagamento.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                            ] else if (!completed &&
                                !expired &&
                                !cancelled &&
                                !delivered &&
                                pharmacyConfirmed &&
                                !clientConfirmed) ...[
                              const SizedBox(height: 12),
                              const Text(
                                'A tua confirmação foi registada. '
                                'Aguarda a confirmação do cliente.',
                                style: TextStyle(
                                  color: Colors.orange,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ] else if (!completed &&
                                !expired &&
                                paid) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  icon: const Icon(
                                    Icons.inventory_2_rounded,
                                  ),
                                  label: Text(
                                    canConfirmDelivery
                                        ? 'Confirmar entrega ao cliente'
                                        : 'Aguardar validação do QR Code',
                                  ),
                                  onPressed: canConfirmDelivery
                                      ? () => _confirmPhysicalDelivery(
                                            reservation,
                                          )
                                      : null,
                                ),
                              ),
                              if (!canConfirmDelivery) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'A entrega só pode ser confirmada depois '
                                  'do pagamento confirmado por ambas as partes '
                                  'e da validação do QR Code.',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ).cascade(index);
                  },
                ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Medicamentos
  // -------------------------------------------------------------------------

  Widget _buildMedicinesTab(PharmacyDashboardState state) {
    final filtered = state.medicines.where((medicine) {
      if (_searchQuery.isEmpty) return true;

      final query = _searchQuery.toLowerCase();

      return medicine.name.toLowerCase().contains(query) ||
          medicine.activeIngredient.toLowerCase().contains(query);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextFormField(
            // A chave limpa o texto quando se carrega no X.
            key: ValueKey(_searchClearCount),
            initialValue: _searchQuery,
            decoration: InputDecoration(
              hintText: 'Pesquisar medicamentos no stock...',
              prefixIcon: const Icon(LucideIcons.search),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() {
                        _searchQuery = '';
                        _searchClearCount++;
                      }),
                    )
                  : null,
            ),
            onChanged: (value) {
              setState(() => _searchQuery = value);
            },
          ).cascade(0),
        ),
        Expanded(
          child: filtered.isEmpty
              ? _buildEmptyState(
                  'Não existem medicamentos para apresentar.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final medicine = filtered[index];

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    LucideIcons.pill,
                                    color: _kBlue,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        medicine.name,
                                        style: FarclikType.title,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        medicine.activeIngredient,
                                        style: FarclikType.caption,
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          if (medicine.requiresPrescription)
                                            _medicineTag(
                                              'Exige receita',
                                              Colors.amber.shade100,
                                              Colors.amber.shade900,
                                            ),
                                          if (medicine.isGeneric)
                                            _medicineTag(
                                              'Genérico',
                                              Colors.blue.shade100,
                                              Colors.blue.shade900,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${medicine.priceKz.toInt()} Kz',
                                      style: FarclikType.number.copyWith(
                                        color: AppColors.primaryDark,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Stock: ${medicine.stockQuantity}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.1,
                                        color: medicine.inStock
                                            ? AppColors.primary
                                            : Colors.red,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const Divider(height: 20),
                            Row(
                              children: [
                                IconButton.outlined(
                                  icon: const Icon(Icons.remove, size: 16),
                                  tooltip: 'Reduzir stock',
                                  onPressed: medicine.stockQuantity > 0
                                      ? () => _changeStock(
                                            medicine,
                                            medicine.stockQuantity - 1,
                                          )
                                      : null,
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text(
                                    '${medicine.stockQuantity}',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton.outlined(
                                  icon: const Icon(Icons.add, size: 16),
                                  tooltip: 'Aumentar stock',
                                  onPressed: () => _changeStock(
                                    medicine,
                                    medicine.stockQuantity + 1,
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    color: AppColors.primary,
                                  ),
                                  tooltip: 'Editar medicamento',
                                  onPressed: () =>
                                      _showAddEditMedicineModal(medicine),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                  ),
                                  tooltip: 'Eliminar medicamento',
                                  onPressed: () =>
                                      _confirmDeleteMedicine(medicine),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ).cascade(index);
                  },
                ),
        ),
      ],
    );
  }

  void _changeStock(MedicineModel medicine, int newStock) {
    _runOperation(
      () => ref
          .read(pharmacyDashboardProvider.notifier)
          .updateStock(medicine.id, newStock),
      successMessage: 'Stock actualizado.',
      failureMessage: 'Não foi possível actualizar o stock.',
    );
  }

  Widget _medicineTag(
    String label,
    Color background,
    Color foreground,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 6,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 10,
          color: foreground,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Future<void> _confirmDeleteMedicine(
    MedicineModel medicine,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar medicamento?'),
        content: Text(
          'Confirma a eliminação de "${medicine.name}" do stock.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await _runOperation(
      () => ref
          .read(pharmacyDashboardProvider.notifier)
          .deleteMedicine(medicine.id),
      successMessage: 'Medicamento eliminado.',
      failureMessage: 'Não foi possível eliminar o medicamento.',
    );
  }

  // -------------------------------------------------------------------------
  // Receitas
  // -------------------------------------------------------------------------

  Widget _buildPrescriptionsTab(PharmacyDashboardState state) {
    if (state.prescriptions.isEmpty) {
      return _buildEmptyState(
        'A consulta e a revisão de receitas ainda não estão disponíveis nesta versão. Quando necessário, o cliente deve apresentar a receita directamente na farmácia.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: state.prescriptions.length,
      itemBuilder: (context, index) {
        final prescription = state.prescriptions[index];

        final isVerified = prescription.status == 'verified';
        final isRejected = prescription.status == 'rejected';

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Iconsax.document_text,
                      color: _kGreen,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Paciente: ${prescription.userName}',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isVerified
                            ? Colors.green.shade100
                            : isRejected
                                ? Colors.red.shade100
                                : Colors.amber.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isVerified
                            ? 'Aprovada'
                            : isRejected
                                ? 'Rejeitada'
                                : 'Pendente',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isVerified
                              ? Colors.green.shade800
                              : isRejected
                                  ? Colors.red.shade800
                                  : Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Medicamento: ${prescription.medicineName}'),
                Text(
                  'Data do pedido: ${prescription.createdAt}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    color: Colors.grey,
                  ),
                ),
                if (prescription.notes != null &&
                    prescription.notes!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Observações: ${prescription.notes}'),
                ],
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    icon: const Icon(
                      Icons.remove_red_eye_rounded,
                      size: 16,
                    ),
                    label: const Text('Analisar receita'),
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (dialogContext) => PrescriptionReviewDialog(
                          prescription: prescription,
                          onReview: (status, notes) {
                            // O diálogo fecha-se sozinho.
                            _runOperation(
                              () => ref
                                  .read(
                                    pharmacyDashboardProvider.notifier,
                                  )
                                  .updatePrescription(
                                    prescription.id,
                                    status,
                                    notes,
                                  ),
                              successMessage: status == 'verified'
                                  ? 'Receita aprovada.'
                                  : 'Receita actualizada.',
                              failureMessage:
                                  'Não foi possível actualizar a receita.',
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ).cascade(index);
      },
    );
  }
}
