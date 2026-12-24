import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/qr_code_widget.dart';
import '../../../reviews/presentation/widgets/rate_experience_dialog.dart';
import '../../domain/reservation_model.dart';
import '../providers/reservations_provider.dart';

final reservationHistoryFilterProvider =
    StateProvider<String>((ref) => 'Todas');

final reservationHistorySearchProvider =
    StateProvider<String>((ref) => '');

bool _isCompletedReservation(ReservationModel reservation) {
  final status = reservation.status.trim().toLowerCase();
  return status == 'levantada' ||
      status == 'completed' ||
      status == 'entregue' ||
      status == 'resgatado';
}

bool _isExpiredReservation(ReservationModel reservation) {
  final status = reservation.status.trim().toLowerCase();
  return status == 'expirada' || status == 'expired';
}

bool _isCancelledReservation(ReservationModel reservation) {
  final status = reservation.status.trim().toLowerCase();
  return status == 'cancelada' ||
      status == 'cancelado' ||
      status == 'cancelled' ||
      status == 'canceled';
}

bool _isQrValidatedReservationPendingCompletion(
  ReservationModel reservation,
) {
  return _isExpiredReservation(reservation) &&
      reservation.qrValidadoEm != null &&
      !_isCancelledReservation(reservation) &&
      !_isCompletedReservation(reservation);
}

class ReservationsScreen extends ConsumerWidget {
  const ReservationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<ReservationStatusNotification?>(
      reservationStatusNotificationProvider,
      (previous, next) {
        if (next == null) return;

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
              backgroundColor: const Color(0xFF173B57),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    next.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    next.message,
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          );

        ref.read(reservationStatusNotificationProvider.notifier).state = null;
      },
    );

    final reservations = ref.watch(reservationsProvider);
    final loadState = ref.watch(reservationsLoadStateProvider);
    final notifier = ref.read(reservationsProvider.notifier);

    final selectedFilter = ref.watch(reservationHistoryFilterProvider);
    final searchQuery = ref.watch(reservationHistorySearchProvider);

    final normalizedQuery = searchQuery.trim().toLowerCase();

    final filteredReservations = reservations.where((reservation) {
      final matchesFilter = switch (selectedFilter) {
        'Em curso' =>
          !_isCompletedReservation(reservation) &&
              (!_isExpiredReservation(reservation) ||
                  _isQrValidatedReservationPendingCompletion(reservation)) &&
              !_isCancelledReservation(reservation),
        'Levantadas' => _isCompletedReservation(reservation),
        'Expiradas' =>
          _isExpiredReservation(reservation) &&
              !_isQrValidatedReservationPendingCompletion(reservation),
        'Canceladas' => _isCancelledReservation(reservation),
        _ => true,
      };

      final matchesSearch = normalizedQuery.isEmpty ||
          reservation.pickupCode.toLowerCase().contains(normalizedQuery) ||
          reservation.medicineName.toLowerCase().contains(normalizedQuery);

      return matchesFilter && matchesSearch;
    }).toList();

    final activeCount = reservations.where((reservation) {
      return !_isCompletedReservation(reservation) &&
          (!_isExpiredReservation(reservation) ||
              _isQrValidatedReservationPendingCompletion(reservation)) &&
          !_isCancelledReservation(reservation);
    }).length;

    final completedCount = reservations.where(_isCompletedReservation).length;

    final expiredCount = reservations.where((reservation) {
      return _isExpiredReservation(reservation) &&
          !_isQrValidatedReservationPendingCompletion(reservation);
    }).length;

    final cancelledCount = reservations.where(_isCancelledReservation).length;

    Widget buildError() {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 54,
                color: AppColors.danger,
              ),
              const SizedBox(height: 16),
              Text(
                'Não foi possível carregar as reservas',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimaryLight,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                loadState.error ?? 'Verifique a ligação e tente novamente.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  color: AppColors.textSecondaryLight,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: notifier.fetchReservations,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }

    Widget buildLoading() {
      return const Center(
        child: CircularProgressIndicator(
          color: AppColors.primary,
        ),
      );
    }

    Widget buildReservationList() {
      final hasError = loadState.error != null;

      return RefreshIndicator(
        color: AppColors.primary,
        backgroundColor: Colors.white,
        onRefresh: notifier.fetchReservations,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          itemCount: filteredReservations.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _ReservationsHeader(),
                  _ReservationFilters(
                    selectedFilter: selectedFilter,
                    searchQuery: searchQuery,
                    totalCount: reservations.length,
                    activeCount: activeCount,
                    completedCount: completedCount,
                    expiredCount: expiredCount,
                    cancelledCount: cancelledCount,
                    onFilterChanged: (filter) {
                      ref
                          .read(reservationHistoryFilterProvider.notifier)
                          .state = filter;
                    },
                    onSearchChanged: (query) {
                      ref
                          .read(reservationHistorySearchProvider.notifier)
                          .state = query;
                    },
                  ),
                  if (hasError)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: AppColors.danger,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Não foi possível actualizar as reservas. '
                              'Os dados anteriormente carregados '
                              'continuam disponíveis.',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                height: 1.4,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Tentar novamente',
                            onPressed: notifier.fetchReservations,
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (filteredReservations.isEmpty)
                    const _FilteredReservationsEmpty(),
                ],
              );
            }

            final reservationIndex = index - 1;
            final reservation = filteredReservations[reservationIndex];

            return _ReservationCard(
              key: ValueKey(reservation.id),
              reservation: reservation,
              onRating: () {
                _showRatingDialog(context, ref, reservation);
              },
              onConfirmPayment: () async {
                try {
                  await ref
                      .read(reservationsProvider.notifier)
                      .confirmarPagamentoComoCliente(
                        reservationId: reservation.id,
                      );

                  if (!context.mounted) return;

                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        behavior: SnackBarBehavior.floating,
                        backgroundColor: AppColors.success,
                        content: Text(
                          'A tua confirmação de pagamento foi registada.',
                        ),
                      ),
                    );
                } catch (e) {
                  if (!context.mounted) return;

                  final errorMessage =
                      e.toString().replaceFirst('Exception: ', '');

                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        behavior: SnackBarBehavior.floating,
                        backgroundColor: AppColors.danger,
                        content: Text(
                          'Não foi possível confirmar o pagamento: '
                          '$errorMessage',
                        ),
                      ),
                    );

                  rethrow;
                }
              },
            )
                .animate(delay: (reservationIndex * 70).ms)
                .fadeIn(duration: 350.ms)
                .slideY(begin: 0.06, end: 0);
          },
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7FBF8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF173B57),
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 76,
        titleSpacing: 20,
        title: Image.asset(
          'FARCLIK_logo.png',
          width: 148,
          height: 52,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return Text(
              'FARCLIK',
              style: GoogleFonts.plusJakartaSans(
                color: const Color(0xFF173B57),
                fontSize: 21,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            );
          },
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar reservas',
            onPressed: notifier.fetchReservations,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: reservations.isNotEmpty
          ? buildReservationList()
          : loadState.isLoading
              ? buildLoading()
              : loadState.error != null
                  ? buildError()
                  : loadState.hasLoaded
                      ? RefreshIndicator(
                          color: AppColors.primary,
                          backgroundColor: Colors.white,
                          onRefresh: notifier.fetchReservations,
                          child: const _EmptyReservations(),
                        )
                      : buildLoading(),
    );
  }

  void _showRatingDialog(
    BuildContext context,
    WidgetRef ref,
    ReservationModel reservation,
  ) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return RateExperienceDialog(
          reservation: reservation,
          onSubmitted: () {
            ref.read(reservationsProvider.notifier).fetchReservations();
          },
        );
      },
    );
  }
}

class _ReservationFilters extends StatefulWidget {
  final String selectedFilter;
  final String searchQuery;
  final int totalCount;
  final int activeCount;
  final int completedCount;
  final int expiredCount;
  final int cancelledCount;
  final ValueChanged<String> onFilterChanged;
  final ValueChanged<String> onSearchChanged;

  const _ReservationFilters({
    required this.selectedFilter,
    required this.searchQuery,
    required this.totalCount,
    required this.activeCount,
    required this.completedCount,
    required this.expiredCount,
    required this.cancelledCount,
    required this.onFilterChanged,
    required this.onSearchChanged,
  });

  @override
  State<_ReservationFilters> createState() => _ReservationFiltersState();
}

class _ReservationFiltersState extends State<_ReservationFilters> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.searchQuery);
  }

  @override
  void didUpdateWidget(covariant _ReservationFilters oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchQuery != _searchController.text) {
      _searchController.value = TextEditingValue(
        text: widget.searchQuery,
        selection: TextSelection.collapsed(offset: widget.searchQuery.length),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    widget.onSearchChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final filters = [
      ('Todas', widget.totalCount),
      ('Em curso', widget.activeCount),
      ('Levantadas', widget.completedCount),
      ('Expiradas', widget.expiredCount),
      ('Canceladas', widget.cancelledCount),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _searchController,
            onChanged: widget.onSearchChanged,
            decoration: InputDecoration(
              hintText: 'Pesquisar código ou medicamento',
              hintStyle: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textSecondaryLight,
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: AppColors.primary,
              ),
              suffixIcon: widget.searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpar pesquisa',
                      onPressed: _clearSearch,
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: AppColors.borderLight,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: AppColors.borderLight,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.4,
                ),
              ),
            ),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              color: AppColors.textPrimaryLight,
            ),
          ),
          const SizedBox(height: 15),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: filters.map((filter) {
                final isSelected = widget.selectedFilter == filter.$1;

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('${filter.$1} (${filter.$2})'),
                    selected: isSelected,
                    onSelected: (_) => widget.onFilterChanged(filter.$1),
                    showCheckmark: false,
                    selectedColor: AppColors.primary,
                    backgroundColor: Colors.white,
                    side: BorderSide(
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.borderLight,
                    ),
                    labelStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isSelected
                          ? Colors.white
                          : AppColors.textSecondaryLight,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilteredReservationsEmpty extends StatelessWidget {
  const _FilteredReservationsEmpty();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 16),
      child: Center(
        child: Column(
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 42,
              color: AppColors.textSecondaryLight,
            ),
            const SizedBox(height: 12),
            Text(
              'Nenhuma reserva encontrada',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimaryLight,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Experimente alterar os filtros ou a pesquisa.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textSecondaryLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReservationsHeader extends StatelessWidget {
  const _ReservationsHeader();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'As minhas reservas',
            style: GoogleFonts.plusJakartaSans(
              color: const Color(0xFF173B57),
              fontSize: 25,
              height: 1.2,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Acompanhe o estado, o prazo e o levantamento '
            'dos seus medicamentos.',
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondaryLight,
              fontSize: 13,
              height: 1.55,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 17),
          Container(
            height: 4,
            width: 42,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ],
      ).animate().fadeIn(duration: 350.ms).slideY(
            begin: 0.04,
            end: 0,
          ),
    );
  }
}

class _EmptyReservations extends StatelessWidget {
  const _EmptyReservations();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: _ReservationsHeader(),
            ),
            const SizedBox(height: 12),
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(34),
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                size: 52,
                color: AppColors.primary,
              ),
            )
                .animate()
                .fadeIn(duration: 500.ms)
                .scale(begin: const Offset(0.85, 0.85)),
            const SizedBox(height: 24),
            Text(
              'Ainda não possui reservas',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimaryLight,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Quando reservar medicamentos numa farmácia, '
              'poderá acompanhar aqui o estado e o prazo da sua reserva.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                height: 1.6,
                color: AppColors.textSecondaryLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReservationCard extends StatefulWidget {
  final ReservationModel reservation;
  final VoidCallback onRating;
  final Future<void> Function() onConfirmPayment;

  const _ReservationCard({
    super.key,
    required this.reservation,
    required this.onRating,
    required this.onConfirmPayment,
  });

  @override
  State<_ReservationCard> createState() => _ReservationCardState();
}

class _ReservationCardState extends State<_ReservationCard> {
  Timer? _timer;
  DateTime _now = DateTime.now();
  bool _isConfirmingPayment = false;

  ReservationModel get reservation => widget.reservation;

  String get _normalizedStatus => reservation.status.trim().toLowerCase();

  bool get _isAwaitingPayment =>
      _normalizedStatus == 'aguardando confirmação' ||
      _normalizedStatus == 'aguardando confirmacao' ||
      _normalizedStatus == 'pending';

  bool get _isPaid => _normalizedStatus == 'pago';

  bool get _isExpired =>
      (_normalizedStatus == 'expirada' || _normalizedStatus == 'expired') &&
      !_qrWasValidated;

  bool get _isCancelled =>
      _normalizedStatus == 'cancelada' ||
      _normalizedStatus == 'cancelado' ||
      _normalizedStatus == 'cancelled' ||
      _normalizedStatus == 'canceled';

  bool get _isCompleted =>
      _normalizedStatus == 'levantada' ||
      _normalizedStatus == 'completed' ||
      _normalizedStatus == 'entregue' ||
      _normalizedStatus == 'resgatado';

  bool get _qrWasValidated => reservation.qrValidadoEm != null;

  bool get _bothPaymentsConfirmed =>
      reservation.clienteConfirmouPagamentoEm != null &&
      reservation.farmaciaConfirmouPagamentoEm != null;

  bool get _isPaymentConfirmed => _isPaid && _bothPaymentsConfirmed;

  bool get _isSaleRegistered => _isCompleted && _bothPaymentsConfirmed;

  bool get _canConfirmPayment =>
      _qrWasValidated &&
      reservation.clienteConfirmouPagamentoEm == null &&
      !_isExpired &&
      !_isCancelled &&
      !_isCompleted &&
      !_isPaymentConfirmed;

  /// Só permite avaliar quando o estado da avaliação é conhecido.
  /// Se a consulta das avaliações falhou, o botão fica oculto para
  /// evitar uma avaliação duplicada.
  bool get _canRate =>
      _isCompleted &&
      reservation.reviewStatusKnown &&
      !reservation.isReviewed;

  /// A reserva foi levantada, mas não foi possível verificar se já
  /// foi avaliada.
  bool get _reviewStatusUnavailable =>
      _isCompleted && !reservation.reviewStatusKnown;

  DateTime? get _expiryDate {
    final value = DateTime.tryParse(reservation.expiryDate);
    return value?.toLocal();
  }

  Duration? get _remainingTime {
    final expiry = _expiryDate;
    if (expiry == null) return null;

    final difference = expiry.difference(_now);
    return difference.isNegative ? Duration.zero : difference;
  }

  bool get _deadlineReached {
    if (_qrWasValidated ||
        _isPaymentConfirmed ||
        _isCompleted ||
        _isExpired ||
        _isCancelled) {
      return false;
    }

    final remaining = _remainingTime;
    return remaining != null && remaining == Duration.zero;
  }

  bool get _hasValidExpiry => _expiryDate != null;

  bool get _canShowQr =>
      reservation.pickupCode.isNotEmpty &&
      !_isExpired &&
      !_isCancelled &&
      !_isCompleted &&
      !_isPaymentConfirmed &&
      !_qrWasValidated &&
      !_deadlineReached;

  Color get _statusColor {
    if (_isCompleted || _isPaymentConfirmed) {
      return AppColors.success;
    }

    if (_isCancelled) return AppColors.textSecondaryLight;

    if (_qrWasValidated && !_isPaymentConfirmed && !_isCompleted) {
      return AppColors.warning;
    }

    if (_isExpired || _deadlineReached) {
      return AppColors.danger;
    }

    if (_isAwaitingPayment) return AppColors.warning;

    return AppColors.info;
  }

  String get _statusText {
    if (_isCompleted) return 'Levantada';
    if (_isCancelled) return 'Cancelada';
    if (_isPaymentConfirmed) return 'Pagamento confirmado';
    if (_qrWasValidated && !_isPaymentConfirmed && !_isCompleted) {
      return 'QR validado — em conclusão';
    }
    if (_isExpired) return 'Expirada';
    if (_deadlineReached) return 'Prazo terminado';
    if (_isAwaitingPayment) return 'Aguardando confirmação';

    return reservation.status;
  }

  IconData get _statusIcon {
    if (_isCompleted) return Icons.check_circle_rounded;
    if (_isCancelled) return Icons.cancel_rounded;
    if (_isPaymentConfirmed) return Icons.verified_rounded;
    if (_qrWasValidated && !_isPaymentConfirmed && !_isCompleted) {
      return Icons.qr_code_rounded;
    }

    if (_isExpired || _deadlineReached) {
      return Icons.timer_off_rounded;
    }

    if (_isAwaitingPayment) return Icons.schedule_rounded;

    return Icons.info_outline_rounded;
  }

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  @override
  void didUpdateWidget(covariant _ReservationCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    final oldReservation = oldWidget.reservation;

    final reservationChanged =
        oldReservation.expiryDate != reservation.expiryDate ||
            oldReservation.status != reservation.status ||
            oldReservation.qrValidadoEm != reservation.qrValidadoEm ||
            oldReservation.clienteConfirmouPagamentoEm !=
                reservation.clienteConfirmouPagamentoEm ||
            oldReservation.farmaciaConfirmouPagamentoEm !=
                reservation.farmaciaConfirmouPagamentoEm;

    if (reservationChanged) {
      _now = DateTime.now();
      _startCountdown();
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    _timer = null;

    if (_expiryDate == null ||
        _qrWasValidated ||
        _isExpired ||
        _isCancelled ||
        _isCompleted ||
        _isPaymentConfirmed) {
      return;
    }

    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (!mounted) return;

        setState(() {
          _now = DateTime.now();
        });

        if (_deadlineReached) {
          _timer?.cancel();
          _timer = null;
        }
      },
    );
  }

  Future<void> _confirmPaymentAsClient() async {
    if (_isConfirmingPayment || !_canConfirmPayment) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(
            Icons.verified_user_rounded,
            color: AppColors.primary,
            size: 38,
          ),
          title: const Text('Confirmar pagamento'),
          content: const Text(
            'Confirma apenas se já efectuou o pagamento presencial '
            'na farmácia. Esta confirmação será associada à sua reserva.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Ainda não paguei'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Já paguei'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isConfirmingPayment = true;
    });

    try {
      await widget.onConfirmPayment();
    } finally {
      if (mounted) {
        setState(() {
          _isConfirmingPayment = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  Widget _buildCountdown() {
    if (!_hasValidExpiry ||
        _qrWasValidated ||
        _isExpired ||
        _isCancelled ||
        _isCompleted ||
        _isPaymentConfirmed) {
      return const SizedBox.shrink();
    }

    if (_deadlineReached) {
      return const _CountdownMessage(
        color: AppColors.danger,
        icon: Icons.timer_off_rounded,
        message: 'O prazo desta reserva terminou. '
            'O código QR já não pode ser utilizado.',
      );
    }

    final remaining = _remainingTime;
    if (remaining == null) return const SizedBox.shrink();

    final isUrgent = remaining.inMinutes < 15;
    final color = isUrgent ? AppColors.danger : AppColors.warning;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.timer_outlined,
              color: color,
              size: 23,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isUrgent
                      ? 'A reserva está quase a expirar'
                      : 'Tempo restante da reserva',
                  style: GoogleFonts.plusJakartaSans(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _formatDuration(remaining),
                  style: GoogleFonts.plusJakartaSans(
                    color: color,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.access_time_filled_rounded,
            color: color.withValues(alpha: 0.65),
            size: 20,
          ),
        ],
      ),
    );
  }

  Widget _buildMedicineImage() {
    final imageUrl = reservation.medicineImageUrl?.trim();

    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        color: AppColors.primaryLight.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.10),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: imageUrl == null || imageUrl.isEmpty
            ? const Icon(
                Icons.medication_rounded,
                size: 36,
                color: AppColors.primary,
              )
            : Image.network(
                imageUrl,
                width: 76,
                height: 76,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return const Icon(
                    Icons.medication_rounded,
                    size: 36,
                    color: AppColors.primary,
                  );
                },
              ),
      ),
    );
  }

  Widget _buildMedicineDetails() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FBF9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.borderLight,
        ),
      ),
      child: Row(
        children: [
          _buildMedicineImage(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MEDICAMENTO',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textSecondaryLight,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  reservation.medicineName,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimaryLight,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '${reservation.totalPriceKz.toStringAsFixed(2)} Kz',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge() {
    return Container(
      constraints: const BoxConstraints(maxWidth: 155),
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: _statusColor.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: _statusColor.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _statusIcon,
            size: 15,
            color: _statusColor,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              _statusText,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                color: _statusColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQrSection() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFFF0FDF4),
            Color(0xFFEFF8FF),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.13),
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.qr_code_2_rounded,
                color: AppColors.primary,
                size: 21,
              ),
              const SizedBox(width: 8),
              Text(
                'Código de levantamento',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimaryLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.07),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: QrCodeWidget(
              data: reservation.pickupCode,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Apresente este código na farmácia para validar '
            'a sua reserva.',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondaryLight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClientPaymentConfirmation() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.payments_outlined,
                color: AppColors.primary,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Já efectuou o pagamento?',
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textPrimaryLight,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Depois de pagar presencialmente na farmácia, '
                      'confirme aqui a sua compra. A farmácia também '
                      'terá de confirmar o recebimento.',
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textSecondaryLight,
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isConfirmingPayment ? null : _confirmPaymentAsClient,
              icon: _isConfirmingPayment
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline_rounded),
              label: Text(
                _isConfirmingPayment
                    ? 'A confirmar pagamento...'
                    : 'Confirmar que já paguei',
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor:
                    AppColors.primary.withValues(alpha: 0.55),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInformationMessage({
    required String message,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.plusJakartaSans(
                color: color,
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuidanceMessage() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: AppColors.primary,
            size: 21,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Acompanhe a sua compra! Confirme o pagamento e '
              'acompanhe as etapas da sua reserva até à entrega '
              'do medicamento. A sua participação é importante!',
              style: GoogleFonts.plusJakartaSans(
                color: const Color(0xFF166534),
                fontSize: 12,
                height: 1.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressTracker() {
    final qrValidated = _qrWasValidated;
    final paymentConfirmed = _isPaymentConfirmed;
    final saleRegistered = _isSaleRegistered;

    final paymentIsActive =
        !paymentConfirmed && (qrValidated || _isCompleted);

    final completionIsActive = paymentConfirmed && !saleRegistered;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.borderLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'PROGRESSO DA RESERVA',
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textSecondaryLight,
                fontSize: 10,
                letterSpacing: 1,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildProgressStep(
                title: 'Reserva',
                subtitle: 'Criada',
                icon: Icons.receipt_long_rounded,
                completed: true,
                active: false,
                isLast: false,
              ),
              _buildProgressStep(
                title: 'Código QR',
                subtitle: 'Validado',
                icon: Icons.qr_code_scanner_rounded,
                completed: qrValidated,
                active: !qrValidated && !paymentConfirmed && !_isCompleted,
                isLast: false,
              ),
              _buildProgressStep(
                title: 'Pagamento',
                subtitle: 'Confirmado',
                icon: Icons.verified_rounded,
                completed: paymentConfirmed,
                active: paymentIsActive,
                isLast: false,
              ),
              _buildProgressStep(
                title: 'Compra',
                subtitle: 'Concluída',
                icon: Icons.check_circle_rounded,
                completed: saleRegistered,
                active: completionIsActive,
                isLast: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProgressStep({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool completed,
    required bool active,
    required bool isLast,
  }) {
    final color =
        completed || active ? AppColors.primary : const Color(0xFFB8C7C0);

    return Expanded(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 2,
                  color: completed || active
                      ? AppColors.primary
                      : const Color(0xFFE3EBE6),
                ),
              ),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: completed
                      ? AppColors.primary
                      : active
                          ? AppColors.primaryLight
                          : const Color(0xFFF1F5F2),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: color.withValues(alpha: 0.35),
                    width: 1.2,
                  ),
                ),
                child: Icon(
                  completed ? Icons.check_rounded : icon,
                  color: completed ? Colors.white : color,
                  size: 19,
                ),
              ),
              Expanded(
                child: Container(
                  height: 2,
                  color: isLast
                      ? Colors.transparent
                      : completed
                          ? AppColors.primary
                          : const Color(0xFFE3EBE6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              color: completed || active
                  ? AppColors.textPrimaryLight
                  : AppColors.textSecondaryLight,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondaryLight,
              fontSize: 9,
              height: 1.3,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(25),
        border: Border.all(
          color: AppColors.borderLight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF173B57).withValues(alpha: 0.045),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.secondaryLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.local_pharmacy_rounded,
                    color: AppColors.secondary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    reservation.pharmacyName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimaryLight,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _buildStatusBadge(),
              ],
            ),
            const SizedBox(height: 18),
            _buildMedicineDetails(),
            _buildCountdown(),
            if (!_isExpired && !_isCancelled) _buildGuidanceMessage(),
            if (!_isExpired && !_isCancelled) _buildProgressTracker(),
            if (_canShowQr) _buildQrSection(),
            if (_qrWasValidated &&
                !_isPaymentConfirmed &&
                !_isCompleted &&
                !_isCancelled) ...[
              if (_canConfirmPayment) _buildClientPaymentConfirmation(),
              if (reservation.clienteConfirmouPagamentoEm != null)
                _buildInformationMessage(
                  message: 'A sua confirmação de pagamento foi registada. '
                      'Aguarde agora a confirmação da farmácia.',
                  color: AppColors.info,
                  icon: Icons.hourglass_top_rounded,
                ),
            ],
            if (_isAwaitingPayment &&
                !_qrWasValidated &&
                !_deadlineReached &&
                !_isExpired &&
                !_isCancelled)
              _buildInformationMessage(
                message: 'Apresente o código QR na farmácia. '
                    'A validação do código não confirma o pagamento.',
                color: AppColors.warning,
                icon: Icons.qr_code_scanner_rounded,
              ),
            if (_isPaymentConfirmed && !_isCompleted)
              _buildInformationMessage(
                message: 'O pagamento foi confirmado pelo cliente '
                    'e pela farmácia. Aguarde a entrega física '
                    'do medicamento. A venda só será concluída '
                    'após o levantamento.',
                color: AppColors.success,
                icon: Icons.verified_rounded,
              ),
            if (_isCompleted && _isSaleRegistered)
              _buildInformationMessage(
                message: 'Obrigado pela preferência! O levantamento '
                    'e o pagamento foram confirmados. A sua compra '
                    'foi concluída com sucesso. Obrigado por escolher '
                    'o FARCLIK. Volte sempre!',
                color: AppColors.success,
                icon: Icons.check_circle_rounded,
              ),
            if (_isCompleted && !_isSaleRegistered)
              _buildInformationMessage(
                message: 'O levantamento foi registado. No entanto, '
                    'a confirmação do pagamento pelas duas partes '
                    'ainda não está completa.',
                color: AppColors.warning,
                icon: Icons.info_outline_rounded,
              ),
            if (_isCancelled)
              _buildInformationMessage(
                message: 'Esta reserva foi cancelada. O registo foi '
                    'mantido no histórico e não representa uma venda concluída.',
                color: AppColors.textSecondaryLight,
                icon: Icons.cancel_outlined,
              ),
            if (_isExpired)
              _buildInformationMessage(
                message: 'Esta reserva expirou. O código QR já não '
                    'pode ser utilizado.',
                color: AppColors.danger,
                icon: Icons.timer_off_rounded,
              ),
            if (_deadlineReached && !_isExpired)
              _buildInformationMessage(
                message: 'O prazo terminou. Aguarde a actualização '
                    'do estado da reserva.',
                color: AppColors.danger,
                icon: Icons.timer_off_rounded,
              ),
            if (_canRate) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: widget.onRating,
                  icon: const Icon(Icons.star_rate_rounded),
                  label: const Text('Avaliar experiência'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(
                      color: AppColors.primary,
                    ),
                    padding: const EdgeInsets.symmetric(
                      vertical: 15,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
            if (reservation.reviewStatusKnown && reservation.isReviewed)
              _buildInformationMessage(
                message: 'Esta reserva já foi avaliada.',
                color: AppColors.success,
                icon: Icons.check_circle_outline_rounded,
              ),
            if (_reviewStatusUnavailable)
              _buildInformationMessage(
                message: 'Não foi possível verificar se esta reserva já '
                    'foi avaliada. Actualize a lista para tentar '
                    'novamente.',
                color: AppColors.warning,
                icon: Icons.info_outline_rounded,
              ),
          ],
        ),
      ),
    );
  }
}

class _CountdownMessage extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String message;

  const _CountdownMessage({
    required this.color,
    required this.icon,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: color.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 21),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.plusJakartaSans(
                color: color,
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
