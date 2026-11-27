import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../controllers/auth_controller.dart';
import '../../core/rede/api.dart';
import '../../core/rede/falha_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/animated_bell_notification.dart';
import '../../widgets/product_image.dart';
import '../support/help_support_page.dart';
import '../../widgets/avatar_iniciais.dart';

class ProfilePage extends StatefulWidget {
  final AuthController authController;
  final VoidCallback onLogout;

  const ProfilePage({
    super.key,
    required this.authController,
    required this.onLogout,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final ApiPdv _api = ApiPdv.padrao();

  /// Estado do rosto vindo do servidor: `cadastrado`, `temFoto`, `consentimentoEm`.
  Map<String, dynamic>? _biometria;
  bool _carregandoBiometria = false;
  bool _salvandoBiometria = false;

  @override
  void initState() {
    super.initState();
    _carregarBiometria();
  }

  bool get _rostoCadastrado => _biometria?['cadastrado'] == true;
  bool get _temFoto => _biometria?['temFoto'] == true;

  Future<void> _carregarBiometria() async {
    final sessao = widget.authController.sessaoAtual;
    if (sessao == null || !sessao.cliente) return;
    setState(() => _carregandoBiometria = true);
    try {
      final resposta = await _api.estadoBiometria(sessao);
      if (!mounted) return;
      setState(() => _biometria = resposta);
    } catch (_) {
      // Sem resposta, o cartão avisa que não deu para consultar e o resto do perfil segue.
    } finally {
      if (mounted) setState(() => _carregandoBiometria = false);
    }
  }

  Future<void> _pedirConsentimentoRosto() async {
    final aceitou = await showDialog<bool>(
      context: context,
      builder: (_) => const _DialogoConsentimentoRosto(),
    );
    if (aceitou != true || !mounted) return;
    await _cadastrarRosto();
  }

  Future<void> _cadastrarRosto() async {
    final sessao = widget.authController.sessaoAtual;
    if (sessao == null) return;
    setState(() => _salvandoBiometria = true);
    try {
      final resposta = await _api.cadastrarBiometria(sessao);
      if (!mounted) return;
      setState(() => _biometria = resposta);
      _avisar('Rosto cadastrado. Agora a porta abre olhando para o leitor.');
    } catch (erro) {
      if (!mounted) return;
      _avisar(falhaDe(erro).mensagem);
    } finally {
      if (mounted) setState(() => _salvandoBiometria = false);
    }
  }

  Future<void> _removerRosto() async {
    final sessao = widget.authController.sessaoAtual;
    if (sessao == null) return;
    setState(() => _salvandoBiometria = true);
    try {
      await _api.removerBiometria(sessao);
      if (!mounted) return;
      _avisar('Rosto removido. Seu cadastro continua valendo.');
      await _carregarBiometria();
    } catch (erro) {
      if (!mounted) return;
      _avisar(falhaDe(erro).mensagem);
    } finally {
      if (mounted) setState(() => _salvandoBiometria = false);
    }
  }

  void _avisar(String mensagem) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagem)));
  }

  Widget _buildAvatarImage(String url, {double size = 90}) {
    if (url.isEmpty) return AvatarIniciais(iniciais: widget.authController.iniciais, tamanho: size);
    if (url.startsWith('data:image')) {
      try {
        final base64Data = url.split(',').last;
        final bytes = base64Decode(base64Data);
        return Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
        );
      } catch (_) {}
    }
    return Image.network(
      ProductImage.formatProxyUrl(url),
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        color: AppColors.navyDark,
        child: Icon(LucideIcons.user, color: Colors.white, size: size * 0.45),
      ),
    );
  }

  /// Galeria ou câmera. O tipo da foto vem do conteúdo, não do nome: a galeria do Android
  /// entrega nomes como "scaled_123.heic" já convertidos para JPEG.
  Future<({XFile? arquivo, Uint8List? bytes, String nome, String? erro})> _escolherFoto(ImageSource origem) async {
    const nada = (arquivo: null, bytes: null, nome: '', erro: null);
    if (origem == ImageSource.camera) {
      final permissao = await Permission.camera.request();
      if (!permissao.isGranted) {
        return (arquivo: null, bytes: null, nome: '', erro: 'Libere a câmera para o app nas configurações do celular.');
      }
    }
    final XFile? arquivo;
    try {
      arquivo = await ImagePicker().pickImage(source: origem, maxWidth: 1200, imageQuality: 85);
    } catch (_) {
      return (arquivo: null, bytes: null, nome: '', erro: 'Não foi possível abrir a ${origem == ImageSource.camera ? 'câmera' : 'galeria'}.');
    }
    if (arquivo == null) return nada;
    final bytes = await arquivo.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) {
      return (arquivo: null, bytes: null, nome: '', erro: 'A foto pode ter até 5 MB.');
    }
    final tipo = _tipoDaImagem(bytes);
    if (tipo == null) {
      return (arquivo: null, bytes: null, nome: '', erro: 'Use uma foto JPG, PNG ou WEBP.');
    }
    return (arquivo: arquivo, bytes: bytes, nome: 'foto.$tipo', erro: null);
  }

  static String? _tipoDaImagem(Uint8List b) {
    if (b.length < 12) return null;
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpg';
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
    if (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
      return 'webp';
    }
    return null;
  }

  void _abrirModalTrocaFoto() {
    XFile? arquivoSelecionado;
    Uint8List? bytesSelecionados;
    String nomeSelecionado = 'foto.jpg';
    String? mensagemErro;
    var enviando = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final imagemPreview = bytesSelecionados;
            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 18,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 28,
              ),
              decoration: BoxDecoration(
                color: isDark ? AppColors.cardSurfaceDark : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Enviar nova foto',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : AppColors.navyDark,
                      ),
                    ),
                    const SizedBox(height: 16),

                    Center(
                      child: Container(
                        width: 80,
                        height: 80,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.primaryOrange,
                            width: 3,
                          ),
                        ),
                        child: imagemPreview == null
                            ? _buildAvatarImage(
                                widget.authController.avatarUrl,
                                size: 80,
                              )
                            : Image.memory(
                                imagemPreview,
                                width: 80,
                                height: 80,
                                fit: BoxFit.cover,
                              ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      arquivoSelecionado?.name ??
                          'JPG ou PNG · até 5 MB',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (mensagemErro != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        mensagemErro!,
                        style: GoogleFonts.poppins(
                          color: const Color(0xFFB42318),
                          fontSize: 12,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        for (final origem in [ImageSource.gallery, if (!kIsWeb) ImageSource.camera]) ...[
                          if (origem == ImageSource.camera) const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 50,
                              child: OutlinedButton.icon(
                                onPressed: enviando
                                    ? null
                                    : () async {
                                        final escolhida = await _escolherFoto(origem);
                                        if (!ctx.mounted) return;
                                        setModalState(() {
                                          if (escolhida.erro != null) {
                                            mensagemErro = escolhida.erro;
                                          } else if (escolhida.bytes != null) {
                                            arquivoSelecionado = escolhida.arquivo;
                                            bytesSelecionados = escolhida.bytes;
                                            nomeSelecionado = escolhida.nome;
                                            mensagemErro = null;
                                          }
                                        });
                                      },
                                icon: Icon(origem == ImageSource.camera ? LucideIcons.camera : LucideIcons.image),
                                label: Text(origem == ImageSource.camera ? 'Tirar foto' : 'Galeria'),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryOrange,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: enviando ||
                                arquivoSelecionado == null ||
                                bytesSelecionados == null
                            ? null
                            : () async {
                                final bytes = bytesSelecionados!;
                                setModalState(() {
                                  enviando = true;
                                  mensagemErro = null;
                                });
                                try {
                                  await widget.authController.enviarFotoPerfil(
                                    bytes: bytes,
                                    nomeArquivo: nomeSelecionado,
                                  );
                                  if (!ctx.mounted) return;
                                  Navigator.of(ctx).pop();
                                  setState(() {});
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Foto do perfil atualizada.',
                                      ),
                                      backgroundColor: Color(0xFFEA580C),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                } catch (erro) {
                                  if (!ctx.mounted) return;
                                  setModalState(() {
                                    mensagemErro = falhaDe(erro).mensagem;
                                  });
                                } finally {
                                  if (ctx.mounted) {
                                    setModalState(() => enviando = false);
                                  }
                                }
                              },
                        icon: enviando
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.upload),
                        label: Text(enviando ? 'Enviando...' : 'Salvar foto'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? AppColors.backgroundDark
          : AppColors.backgroundLight,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Meu perfil',
          style: GoogleFonts.poppins(
            color: isDark ? Colors.white : AppColors.navyDark,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 90),
          physics: const BouncingScrollPhysics(),
          child: Column(
            children: [
              // ==========================================
              // CARD DO MORADOR COM SININHO ANIMADO À ESQUERDA DA FOTO
              // ==========================================
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: AppColors.cardShadow,
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : Colors.transparent,
                  ),
                ),
                child: Column(
                  children: [
                    // Linha da Foto com Sininho Animado à Esquerda da Foto
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Sininho animado quando houver notificações ao lado esquerdo da foto
                        AnimatedBellNotification(
                          unreadCount:
                              widget.authController.unreadNotifications,
                          onClearNotifications: () =>
                              widget.authController.clearNotifications(),
                        ),
                        const SizedBox(width: 8),

                        // Foto de Perfil com Botão de Câmera
                        GestureDetector(
                          onTap: _abrirModalTrocaFoto,
                          child: Stack(
                            children: [
                              Container(
                                width: 86,
                                height: 86,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.primaryOrange,
                                    width: 3,
                                  ),
                                ),
                                child: _buildAvatarImage(
                                  widget.authController.avatarUrl,
                                  size: 86,
                                ),
                              ),
                              Positioned(
                                bottom: 0,
                                right: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryOrange,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    LucideIcons.camera,
                                    color: Colors.white,
                                    size: 14,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _abrirModalTrocaFoto,
                      icon: Icon(
                        LucideIcons.camera,
                        size: 14,
                        color: AppColors.primaryOrange,
                      ),
                      label: Text(
                        'Trocar foto',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryOrange,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.authController.userName,
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : AppColors.navyDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.authController.userEmail,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryOrange.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.building2,
                                color: AppColors.primaryOrange,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                [widget.authController.condoName, widget.authController.unit].where((t) => t.trim().isNotEmpty).join(' • '),
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? Colors.white
                                      : AppColors.navyDark,
                                ),
                              ),
                            ],
                          ),
                          if (widget.authController.cep.isNotEmpty) const SizedBox(height: 4),
                          if (widget.authController.cep.isNotEmpty) Text(
                            'CEP ${widget.authController.cep}',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFEA580C),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ==========================================
              // MUDANÇA DE TEMA PARA ESCURO / CLARO
              // ==========================================
              Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: AppColors.cardShadow,
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : Colors.transparent,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  child: ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primaryOrange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        widget.authController.isDarkMode
                            ? LucideIcons.moon
                            : LucideIcons.sun,
                        color: AppColors.primaryOrange,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      'Tema do Aplicativo',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : AppColors.navyDark,
                      ),
                    ),
                    subtitle: Text(
                      widget.authController.isDarkMode
                          ? 'Tema Escuro Ativado'
                          : 'Tema Claro Ativado',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.textSecondary,
                      ),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: widget.authController.isDarkMode
                            ? AppColors.primaryOrange
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        widget.authController.isDarkMode ? 'Escuro' : 'Claro',
                        style: GoogleFonts.poppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: widget.authController.isDarkMode
                              ? Colors.white
                              : AppColors.navyDark,
                        ),
                      ),
                    ),
                    onTap: () {
                      widget.authController.toggleTheme();
                      setState(() {});
                    },
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // ==========================================
              // ACORDEON DE CARTÕES & FORMAS DE PAGAMENTO
              // ==========================================
              Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: AppColors.cardShadow,
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : Colors.transparent,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(22),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: ExpansionTile(
                      initiallyExpanded: true,
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primaryOrange.withValues(
                            alpha: 0.12,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          LucideIcons.creditCard,
                          color: AppColors.primaryOrange,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        'Cartões & Formas de Pagamento',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : AppColors.navyDark,
                        ),
                      ),
                      subtitle: Text(
                        'Veja como escolher e pagar seu pedido com segurança',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.textSecondary,
                        ),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        Divider(
                          color: isDark
                              ? AppColors.borderDark
                              : Colors.grey.shade200,
                        ),
                        const SizedBox(height: 6),

                        // Informações de pagamento sem exibir dados fictícios de cartão ou saldo.
                        _buildPaymentCardItem(
                          title: 'Pix',
                          subtitle: 'Escolha Pix ao finalizar a compra. O QR Code ou código Copia e Cola é gerado para o pedido.',
                          badgeText: 'No checkout',
                          badgeColor: const Color(0xFF0D9488),
                          icon: LucideIcons.qrCode,
                          isDark: isDark,
                        ),
                        const SizedBox(height: 10),
                        _buildPaymentCardItem(
                          title: 'Cartão',
                          subtitle: 'Os dados são informados na etapa de pagamento e processados pelo provedor. O app não mostra o número completo no perfil.',
                          badgeText: 'Seguro',
                          badgeColor: const Color(0xFF0284C7),
                          icon: LucideIcons.creditCard,
                          isDark: isDark,
                        ),
                        const SizedBox(height: 12),

                        // Botão de Adicionar Nova Forma de Pagamento
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: AppColors.primaryOrange,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: Icon(
                              LucideIcons.plus,
                              size: 16,
                              color: AppColors.primaryOrange,
                            ),
                            label: Text(
                              'Ver opções de pagamento',
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryOrange,
                              ),
                            ),
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'As opções de pagamento aparecem ao finalizar uma compra.',
                                  ),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // ==========================================
              // SMART ACCESS & SEGURANÇA (BOTÕES DE LIGA/DESLIGA TOTALMENTE OCULTOS!)
              // ==========================================
              Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: AppColors.cardShadow,
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : Colors.transparent,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          'Permissões & Credenciais de Acesso',
                          style: GoogleFonts.poppins(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: isDark ? Colors.white : AppColors.navyDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),

                      // Item 1: rosto do morador, com o estado real vindo do servidor
                      _buildStatusRow(
                        title: 'Smart Access Biométrico',
                        subtitle: _carregandoBiometria
                            ? 'Consultando o servidor...'
                            : _biometria == null
                                ? 'Não deu para consultar a abertura facial agora'
                                : _rostoCadastrado
                                    ? 'Seu rosto abre as portas do condomínio'
                                    : _temFoto
                                        ? 'Cadastre o rosto para abrir a porta sem o celular'
                                        : 'Envie uma foto no perfil para usar o rosto',
                        status: _carregandoBiometria
                            ? '...'
                            : _rostoCadastrado
                                ? 'Ativo'
                                : 'Inativo',
                        statusColor:
                            _rostoCadastrado ? AppColors.successGreen : Colors.grey,
                        icon: LucideIcons.fingerprint,
                        isDark: isDark,
                      ),
                      if (widget.authController.sessaoAtual?.cliente == true &&
                          !_carregandoBiometria &&
                          _biometria != null) ...[
                        if (_rostoCadastrado)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _salvandoBiometria ? null : _removerRosto,
                              icon: Icon(
                                LucideIcons.trash2,
                                size: 16,
                                color: Colors.red.shade400,
                              ),
                              label: Text(
                                'Excluir meu rosto',
                                style: GoogleFonts.poppins(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.red.shade400,
                                ),
                              ),
                            ),
                          )
                        else if (_temFoto)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed:
                                  _salvandoBiometria ? null : _pedirConsentimentoRosto,
                              icon: Icon(
                                LucideIcons.fingerprint,
                                size: 16,
                                color: AppColors.primaryOrange,
                              ),
                              label: Text(
                                _salvandoBiometria
                                    ? 'Cadastrando...'
                                    : 'Cadastrar meu rosto',
                                style: GoogleFonts.poppins(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primaryOrange,
                                ),
                              ),
                            ),
                          ),
                      ],
                      Divider(
                        color: isDark
                            ? AppColors.borderDark
                            : Colors.grey.shade200,
                      ),

                      // Item 2: Verificação 18+ (Sem botão liga/desliga)
                      _buildStatusRow(
                        title: 'Maior de 18 Anos',
                        subtitle: widget.authController.isMaior18
                            ? 'Maioridade ativa: todas as categorias visíveis'
                            : 'Menor de 18 anos',
                        status: widget.authController.isMaior18
                            ? 'Verificado'
                            : 'Restrito',
                        statusColor: widget.authController.isMaior18
                            ? AppColors.successGreen
                            : Colors.grey,
                        icon: LucideIcons.wine,
                        isDark: isDark,
                      ),
                      Divider(
                        color: isDark
                            ? AppColors.borderDark
                            : Colors.grey.shade200,
                      ),

                      // Item 3: Permissão de Portas & Freezers (Sem botão liga/desliga)
                      _buildStatusRow(
                        title: 'Permissão Smart Access',
                        subtitle:
                            'Portas e freezers autorizados na unidade ativa',
                        status: 'Liberado',
                        statusColor: AppColors.successGreen,
                        icon: LucideIcons.qrCode,
                        isDark: isDark,
                      ),
                      Divider(
                        color: isDark
                            ? AppColors.borderDark
                            : Colors.grey.shade200,
                      ),

                      // Item 4: Notificações Push (Sem botão liga/desliga)
                      _buildStatusRow(
                        title: 'Notificações de Acesso & Compras',
                        subtitle:
                            'Alertas de compras e confirmação de destravamento',
                        status: 'Ativas',
                        statusColor: AppColors.successGreen,
                        icon: LucideIcons.bellRing,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // ==========================================
              // OUTRAS OPÇÕES: AJUDA & SAIR
              // ==========================================
              Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: AppColors.cardShadow,
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : Colors.transparent,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(22),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            LucideIcons.helpCircle,
                            color: AppColors.primaryOrange,
                          ),
                          title: Text(
                            'Ajuda & Perguntas Frequentes',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : AppColors.navyDark,
                            ),
                          ),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => HelpSupportPage(
                                  authController: widget.authController,
                                ),
                              ),
                            );
                          },
                        ),
                        Divider(
                          height: 1,
                          color: isDark
                              ? AppColors.borderDark
                              : Colors.grey.shade200,
                        ),
                        ListTile(
                          leading: const Icon(
                            LucideIcons.logOut,
                            color: Colors.redAccent,
                          ),
                          title: Text(
                            'Sair da Conta',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.redAccent,
                            ),
                          ),
                          onTap: widget.onLogout,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentCardItem({
    required String title,
    required String subtitle,
    required String badgeText,
    required Color badgeColor,
    required IconData icon,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.cardSurfaceDarkSecondary
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppColors.borderDark : Colors.grey.shade200,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primaryOrange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryOrange, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : AppColors.navyDark,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badgeText,
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow({
    required String title,
    required String subtitle,
    required String status,
    required Color statusColor,
    required IconData icon,
    required bool isDark,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primaryOrange.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryOrange, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : AppColors.navyDark,
                  ),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.check, size: 12, color: statusColor),
                const SizedBox(width: 4),
                Text(
                  status,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Consentimento do rosto: dado sensível, com aceite próprio e a opção de excluir depois.
class _DialogoConsentimentoRosto extends StatefulWidget {
  const _DialogoConsentimentoRosto();

  @override
  State<_DialogoConsentimentoRosto> createState() => _DialogoConsentimentoRostoState();
}

class _DialogoConsentimentoRostoState extends State<_DialogoConsentimentoRosto> {
  bool _aceitou = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Consentimento para usar seu rosto',
        style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Para abrir a porta pelo reconhecimento facial, guardamos apenas um código '
              'matemático calculado a partir da sua foto de cadastro. A foto em si não é '
              'copiada nem enviada a outro lugar.',
              style: GoogleFonts.poppins(fontSize: 12.5, height: 1.45),
            ),
            const SizedBox(height: 10),
            Text(
              'Esse código é um dado pessoal sensível. Você pode excluí-lo quando quiser, '
              'no seu perfil, e continuar entrando pelo aplicativo ou pelo QR Code.',
              style: GoogleFonts.poppins(fontSize: 12.5, height: 1.45),
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _aceitou,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: AppColors.primaryOrange,
              onChanged: (valor) => setState(() => _aceitou = valor == true),
              title: Text(
                'Autorizo o uso do meu rosto para abrir as portas do condomínio.',
                style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('Agora não', style: GoogleFonts.poppins(fontSize: 12.5)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primaryOrange),
          onPressed: _aceitou ? () => Navigator.of(context).pop(true) : null,
          child: Text(
            'Autorizar e cadastrar',
            style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
