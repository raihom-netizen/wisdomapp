/// Leitor de boleto / conta de consumo / nota fiscal para o Financeiro
/// (copiado do Controle Total; seletor de arquivo direto do file_picker).
/// ============================================================================
/// Separado do leitor do Vendas de propósito. Aquele lê código de PRODUTO em
/// fluxo contínuo e não precisa guardar a imagem; este precisa de duas coisas
/// que custam caro ali: `returnImage` (o quadro da câmera, para virar anexo) e
/// a parada no primeiro documento válido.
///
/// Pedido do dono (24/10/2026): «ao ler nota ou boleto, já fica em anexo do
/// lançamento como imagem ou PDF». Por isso o resultado carrega SEMPRE os
/// bytes do que foi lido — o quadro da câmera, a foto da galeria ou o PDF —
/// e quem grava o lançamento sobe isso como comprovante.
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/extrato_import_service.dart';
import '../services/smart_input_pdf_text_service.dart';
import '../utils/documento_fiscal_lido.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';


/// O que saiu da leitura: o documento interpretado e o arquivo para anexar.
class DocumentoFiscalCapturado {
  const DocumentoFiscalCapturado({
    required this.doc,
    this.anexoBytes,
    this.anexoNome = '',
    this.anexoMime = '',
    this.beneficiarioNome = '',
    this.beneficiarioCnpj = '',
  });

  final DocumentoFiscalLido doc;

  /// Fornecedor lido do texto do boleto (o código de barras não traz).
  /// Vazio quando a leitura veio só da câmera de código.
  final String beneficiarioNome;
  final String beneficiarioCnpj;

  /// Imagem (quadro da câmera / foto) ou PDF. Null = sem anexo.
  final Uint8List? anexoBytes;
  final String anexoNome;
  final String anexoMime;

  bool get temAnexo => (anexoBytes?.isNotEmpty ?? false);
}

/// Pergunta de onde vem e devolve o documento lido. Null = desistiu ou nada
/// reconhecido.
Future<DocumentoFiscalCapturado?> lerDocumentoFiscal(
  BuildContext context,
) async {
  final origem = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Text(tr('Ler boleto ou nota fiscal'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              tr('Eu trago o valor, o vencimento e o fornecedor — e o arquivo '
              'fica anexado no lançamento.'),
              style: TextStyle(fontSize: 12.5),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.qr_code_scanner_rounded),
            title: Text(tr('Apontar a câmera')),
            subtitle: Text(tr('Código de barras do boleto ou QR da nota')),
            onTap: () => Navigator.pop(ctx, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.image_rounded),
            title: Text(tr('Foto já tirada')),
            subtitle: Text(tr('Da galeria ou dos Arquivos')),
            onTap: () => Navigator.pop(ctx, 'galeria'),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_rounded),
            title: Text(tr('PDF do boleto ou da nota')),
            onTap: () => Navigator.pop(ctx, 'pdf'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (origem == null || !context.mounted) return null;

  switch (origem) {
    case 'camera':
      return Navigator.of(context).push<DocumentoFiscalCapturado>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const _CameraDocumentoFiscalPage(),
        ),
      );
    case 'galeria':
      return _deImagem(context);
    case 'pdf':
      return _dePdf(context);
  }
  return null;
}

/// Lê um arquivo que JÁ foi escolhido — imagem ou PDF.
///
/// Existe separado do fluxo com seletor porque o card «Lançar por aqui» já
/// pegou o arquivo: mandar a pessoa escolher de novo, só para extrair os
/// dados, era o motivo de haver dois botões fazendo quase a mesma coisa.
///
/// Devolve null quando não dá para reconhecer boleto nem nota — aí quem chama
/// segue com a importação normal (recibo, cupom, extrato).
Future<DocumentoFiscalCapturado?> lerDocumentoFiscalDeBytes(
  Uint8List bytes, {
  required String nome,
  required String mime,
}) async {
  if (bytes.isEmpty) return null;
  final ehPdf = mime.contains('pdf') || nome.toLowerCase().endsWith('.pdf');
  final texto = ehPdf
      ? await SmartInputPdfTextService.extractPlainText(bytes, sourceName: nome)
      : await ExtratoImportService.extrairTexto(
          ExtratoArquivo(nome: nome, bytes: bytes),
        );
  // Página inteira: procurar o código no meio do texto (não juntar tudo).
  final doc = DocumentoFiscal.procurarNoTexto(texto);
  if (doc == null) return null;
  final benef = DocumentoFiscal.beneficiarioNoTexto(texto);
  return DocumentoFiscalCapturado(
    doc: doc,
    anexoBytes: bytes,
    anexoNome: nome,
    anexoMime: mime,
    beneficiarioNome: benef.nome,
    beneficiarioCnpj: benef.cnpj,
  );
}

/// Beneficiário do quadro que a câmera guardou: a câmera só lê o código, então
/// o nome sai de um OCR do mesmo quadro. Falhou → vazio (o lançamento segue).
Future<({String nome, String cnpj})> beneficiarioDoAnexo(
  DocumentoFiscalCapturado lido,
) async {
  final bytes = lido.anexoBytes;
  if (bytes == null || bytes.isEmpty) return (nome: '', cnpj: '');
  try {
    final ehPdf = lido.anexoMime.contains('pdf');
    final texto = ehPdf
        ? await SmartInputPdfTextService.extractPlainText(bytes,
            sourceName: lido.anexoNome)
        : await ExtratoImportService.extrairTexto(
            ExtratoArquivo(
                nome: lido.anexoNome.isEmpty ? 'documento.jpg' : lido.anexoNome,
                bytes: bytes),
          );
    return DocumentoFiscal.beneficiarioNoTexto(texto);
  } catch (_) {
    return (nome: '', cnpj: '');
  }
}

/// Foto já tirada: o código de barras some numa foto torta com frequência, por
/// isso aqui o texto vem do OCR que o Financeiro já usa e a linha digitável é
/// procurada nele.
Future<DocumentoFiscalCapturado?> _deImagem(BuildContext context) async {
  Uint8List? bytes;
  if (kIsWeb) {
    final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    bytes = r?.files.firstOrNull?.bytes;
  } else {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 90);
    bytes = await x?.readAsBytes();
  }
  if (bytes == null || bytes.isEmpty) return null;
  return lerDocumentoFiscalDeBytes(bytes,
      nome: 'documento.jpg', mime: 'image/jpeg');
}

Future<DocumentoFiscalCapturado?> _dePdf(BuildContext context) async {
  final r = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
    withData: true,
  );
  final f = r?.files.firstOrNull;
  if (f == null) return null;
  final bytes = f.bytes ?? Uint8List(0);
  if (bytes.isEmpty) return null;
  return lerDocumentoFiscalDeBytes(bytes,
      nome: f.name.isEmpty ? 'documento.pdf' : f.name,
      mime: 'application/pdf');
}

/// Câmera que para no PRIMEIRO documento fiscal válido e guarda o quadro.
class _CameraDocumentoFiscalPage extends StatefulWidget {
  const _CameraDocumentoFiscalPage();

  @override
  State<_CameraDocumentoFiscalPage> createState() =>
      _CameraDocumentoFiscalPageState();
}

class _CameraDocumentoFiscalPageState
    extends State<_CameraDocumentoFiscalPage> {
  // `returnImage` é o que permite anexar o que foi lido sem pedir uma segunda
  // foto à pessoa. Formatos: ITF e Code128 são os do boleto; QR é o da NFC-e.
  final MobileScannerController _ctrl = MobileScannerController(
    formats: const [
      BarcodeFormat.itf14,
      BarcodeFormat.code128,
      BarcodeFormat.qrCode,
    ],
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 250,
    returnImage: true,
    autoStart: true,
  );

  bool _pronto = false;
  String _aviso = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _aoLer(BarcodeCapture captura) {
    if (_pronto) return;
    for (final b in captura.barcodes) {
      final bruto = (b.rawValue ?? '').trim();
      if (bruto.isEmpty) continue;
      final doc = DocumentoFiscal.interpretar(bruto);
      if (doc == null) {
        // Leu alguma coisa, mas não é boleto nem nota: dizer isso é melhor do
        // que deixar a câmera aberta parecendo que não leu nada.
        if (mounted && _aviso.isEmpty) {
          setState(() => _aviso =
              'Isso não parece boleto nem nota fiscal. Aponte para o código '
              'de barras ou para o QR.');
        }
        continue;
      }
      _pronto = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(
        DocumentoFiscalCapturado(
          doc: doc,
          anexoBytes: captura.image,
          anexoNome: '${doc.rotuloTipo.toLowerCase()}.jpg',
          anexoMime: 'image/jpeg',
        ),
      );
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(tr('Boleto ou nota fiscal')),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _ctrl, onDetect: _aoLer),
          Positioned(
            left: 16,
            right: 16,
            bottom: 28,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                trv(_aviso.isNotEmpty
                    ? _aviso
                    : 'Aponte para o código de barras do boleto ou para o QR '
                        'da nota. Eu paro sozinho quando reconhecer.'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white, fontSize: 12.5, height: 1.3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
