
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';

class SubscriptionPaymentDialog extends StatefulWidget {
  final double monthlyFee;

  final Future<bool> Function({
    required String paymentMethod,
    required String referenceNumber,
    required int periodMonths,
    required Uint8List proofBytes,
    required String proofFileName,
    String? notes,
  }) onSubmit;

  const SubscriptionPaymentDialog({
    super.key,
    required this.monthlyFee,
    required this.onSubmit,
  });

  @override
  State<SubscriptionPaymentDialog> createState() =>
      _SubscriptionPaymentDialogState();
}

class _SubscriptionPaymentDialogState
    extends State<SubscriptionPaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _referenceController = TextEditingController();
  final _notesController = TextEditingController();

  String _paymentMethod = 'Transferência IBAN';
  int _periodMonths = 3;

  Uint8List? _proofBytes;
  String? _proofFileName;

  bool _isSubmitting = false;

  static const int _maxFileSize = 10 * 1024 * 1024;

  double get _totalAmount => widget.monthlyFee * _periodMonths;

  @override
  void dispose() {
    _referenceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String _formatKz(num value) {
    final formatted = value.toStringAsFixed(0);
    final buffer = StringBuffer();

    for (var i = 0; i < formatted.length; i++) {
      buffer.write(formatted[i]);

      final remaining = formatted.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) {
        buffer.write('.');
      }
    }

    return '${buffer.toString()} Kz';
  }

  Future<void> _selectProof() async {
    if (_isSubmitting) return;

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
        withData: true,
        allowMultiple: false,
      );

      if (!mounted || result == null || result.files.isEmpty) return;

      final file = result.files.single;
      final bytes = file.bytes;

      if (bytes == null || bytes.isEmpty) {
        _showMessage(
          'Não foi possível ler o ficheiro seleccionado.',
          isError: true,
        );
        return;
      }

      if (file.size > _maxFileSize) {
        _showMessage(
          'O comprovativo não pode ultrapassar 10 MB.',
          isError: true,
        );
        return;
      }

      setState(() {
        _proofBytes = bytes;
        _proofFileName = file.name;
      });
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        'Erro ao seleccionar o comprovativo: $e',
        isError: true,
      );
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? Colors.red.shade700 : AppColors.primary,
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    if (!_formKey.currentState!.validate()) return;

    if (_proofBytes == null || _proofFileName == null) {
      _showMessage(
        'Anexa o comprovativo da transferência antes de continuar.',
        isError: true,
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final success = await widget.onSubmit(
        paymentMethod: _paymentMethod,
        referenceNumber: _referenceController.text.trim(),
        periodMonths: _periodMonths,
        proofBytes: _proofBytes!,
        proofFileName: _proofFileName!,
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
      );

      if (!mounted) return;

      if (!success) {
        setState(() => _isSubmitting = false);
        _showMessage(
          'O pagamento não foi registado. Verifica a ligação e tenta novamente.',
          isError: true,
        );
        return;
      }

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      setState(() => _isSubmitting = false);
      _showMessage(
        'Não foi possível enviar o comprovativo: $e',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SizedBox(
          height: screenHeight * 0.84,
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.workspace_premium_rounded,
                          color: AppColors.primary,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Renovar subscrição',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF173B57),
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Pagamento da farmácia',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fechar',
                        onPressed: _isSubmitting
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.primary.withValues(alpha: 0.10),
                                  const Color(0xFFEFF8F1),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.primary.withValues(
                                  alpha: 0.20,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'MENSALIDADE',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  _formatKz(widget.monthlyFee),
                                  style: const TextStyle(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF173B57),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Valor mensal da subscrição FARCLIK',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Plano de renovação',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF173B57),
                            ),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<int>(
                            initialValue: _periodMonths,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Período',
                              prefixIcon: const Icon(Icons.calendar_month),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            items: [3, 6, 12].map((months) {
                              return DropdownMenuItem<int>(
                                value: months,
                                child: Text(
                                  '$months meses — ${_formatKz(widget.monthlyFee * months)}',
                                ),
                              );
                            }).toList(),
                            onChanged: _isSubmitting
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() {
                                        _periodMonths = value;
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0F8F2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AppColors.primary.withValues(
                                  alpha: 0.25,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Total a pagar',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF173B57),
                                    ),
                                  ),
                                ),
                                Text(
                                  _formatKz(_totalAmount),
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Dados bancários',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF173B57),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF4F8FC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFDCE8F2),
                              ),
                            ),
                            child: const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '🇦🇴 Dados para pagamento',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                                SizedBox(height: 12),
                                _BankDetailRow(
                                  label: 'Banco',
                                  value: 'BFA / BAI / Atlântico',
                                ),
                                _BankDetailRow(
                                  label: 'Titular',
                                  value: 'FarmaJá Angola Lda',
                                ),
                                _BankDetailRow(
                                  label: 'IBAN',
                                  value: 'AO06 0040 0000 8192 1001 3018 9',
                                ),
                                _BankDetailRow(
                                  label: 'Mensalidade',
                                  value: '15.000 Kz / mês',
                                  valueColor: AppColors.primary,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Informações do pagamento',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF173B57),
                            ),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _paymentMethod,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Método de pagamento',
                              prefixIcon: const Icon(Icons.payment_rounded),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Transferência IBAN',
                                child: Text('Transferência IBAN (BFA / BAI)'),
                              ),
                              DropdownMenuItem(
                                value: 'Multicaixa Express',
                                child: Text('Multicaixa Express'),
                              ),
                              DropdownMenuItem(
                                value: 'BAI Directo',
                                child: Text('BAI Directo'),
                              ),
                            ],
                            onChanged: _isSubmitting
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() {
                                        _paymentMethod = value;
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _referenceController,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'N.º do comprovativo / referência *',
                              hintText: 'Ex.: MCX-882319',
                              prefixIcon: const Icon(Icons.tag_rounded),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                    ? 'Insira a referência do pagamento'
                                    : null,
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: _isSubmitting ? null : _selectProof,
                            icon: const Icon(Icons.upload_file_rounded),
                            label: Text(
                              _proofFileName == null
                                  ? 'Anexar comprovativo (PDF ou imagem)'
                                  : 'Alterar comprovativo',
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(
                                double.infinity,
                                50,
                              ),
                            ),
                          ),
                          if (_proofFileName != null) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Icon(
                                  Icons.attach_file,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _proofFileName!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remover ficheiro',
                                  onPressed: _isSubmitting
                                      ? null
                                      : () {
                                          setState(() {
                                            _proofBytes = null;
                                            _proofFileName = null;
                                          });
                                        },
                                  icon: const Icon(
                                    Icons.close,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _notesController,
                            minLines: 2,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: 'Observações / NIF da farmácia',
                              alignLabelWithHint: true,
                              prefixIcon: const Icon(Icons.notes_rounded),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'O comprovativo será enviado para validação do administrador. '
                            'A subscrição só será activada após aprovação.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 19,
                              height: 19,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.send_rounded),
                      label: Text(
                        _isSubmitting
                            ? 'A enviar...'
                            : 'Enviar comprovativo — ${_formatKz(_totalAmount)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onPressed: _isSubmitting ? null : _submit,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BankDetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _BankDetailRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black54,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                color: valueColor ?? const Color(0xFF173B57),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
