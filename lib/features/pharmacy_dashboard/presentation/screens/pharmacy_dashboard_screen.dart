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
FadeEffect(duration: Duration(milliseconds: 380), curve: Curves.easeOut),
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
String _selectedStatsPeriod = 'Dia';
bool _isSigningOut = false;

int _lastTabIndex = 0;

final Set<String> _processingReservations = {};

@override
void initState() {
super.initState();

_tabController = TabController(length: 5, vsync: this);  
_tabController.addListener(_handleTabChange);  

WidgetsBinding.instance.addPostFrameCallback((_) {  
  if (mounted) {  
    ref.read(pharmacyDashboardProvider.notifier).loadDashboardData();  
  }  
});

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
    _showMessage('$failureMessage Detalhe:$e', isError: true);  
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

void _showPaymentModal() {
showDialog<void>(
context: context,
builder: (dialogContext) => SubscriptionPaymentDialog(
onSubmit: ({
required paymentMethod,
required referenceNumber,
required proofUrl,
notes,
}) async {
return await ref
.read(pharmacyDashboardProvider.notifier)
.submitPaymentProof(
paymentMethod: paymentMethod,
referenceNumber: referenceNumber,
proofUrl: proofUrl,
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
style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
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

Future<void> _confirmPhysicalDelivery(dynamic reservation) async {
final reservationId = reservation.id as String;

if (_processingReservations.contains(reservationId)) return;  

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

  await ref.read(pharmacyDashboardProvider.notifier).loadDashboardData();  

  if (mounted) {  
    _showMessage('Medicação entregue com sucesso.');  
  }  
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
style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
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
colors: [AppColors.primaryDark, AppColors.primary],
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
colors: [Colors.transparent, Colors.black],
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
              if (state.isLoading) const LinearProgressIndicator(minHeight: 3),  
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
if (state.error != null && state.error!.trim().isNotEmpty) {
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
fontWeight: FontWeight.
