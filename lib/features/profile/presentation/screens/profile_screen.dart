
class _ProfileHero extends ConsumerStatefulWidget {
  final String fullName;
  final String email;
  final String initials;
  final String roleLabel;
  final Color roleColor;
  final Color roleBackground;
  final String? avatarPath;
  final bool canEditAvatar;
  final VoidCallback onEditAvatar;

  const _ProfileHero({
    required this.fullName,
    required this.email,
    required this.initials,
    required this.roleLabel,
    required this.roleColor,
    required this.roleBackground,
    required this.avatarPath,
    required this.canEditAvatar,
    required this.onEditAvatar,
  });

  @override
  ConsumerState<_ProfileHero> createState() => _ProfileHeroState();
}

class _ProfileHeroState extends ConsumerState<_ProfileHero> {
  Future<String>? _avatarFuture;

  @override
  void initState() {
    super.initState();
    _loadAvatar();
  }

  @override
  void didUpdateWidget(covariant _ProfileHero oldWidget) {
    super.didUpdateWidget(oldWidget);

    final oldPath = oldWidget.avatarPath?.trim() ?? '';
    final newPath = widget.avatarPath?.trim() ?? '';

    if (oldPath != newPath) {
      _loadAvatar();
    }
  }

  void _loadAvatar() {
    final path = widget.avatarPath?.trim() ?? '';

    if (path.isEmpty) {
      _avatarFuture = null;
      return;
    }

    _avatarFuture = ref
        .read(supabaseStorageServiceProvider)
        .createSignedUrl(
          bucket: SupabaseStorageService.avatarsBucket,
          path: path,
          expiresInSeconds: 3600,
        );
  }

  Widget _avatarInitials() {
    return Text(
      widget.initials,
      style: const TextStyle(
        color: AppColors.primaryDark,
        fontSize: 25,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(authProvider).isLoading;

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF168B48),
            Color(0xFF0F766E),
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.17),
            blurRadius: 24,
            offset: const Offset(0, 11),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.65),
              ),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 39,
                  backgroundColor: Colors.white,
                  child: _avatarFuture == null
                      ? _avatarInitials()
                      : FutureBuilder<String>(
                          future: _avatarFuture,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState ==
                                    ConnectionState.done &&
                                snapshot.hasData &&
                                snapshot.data!.isNotEmpty) {
                              return CircleAvatar(
                                radius: 39,
                                backgroundColor: Colors.white,
                                backgroundImage:
                                    NetworkImage(snapshot.data!),
                                onBackgroundImageError: (_, __) {},
                              );
                            }

                            return _avatarInitials();
                          },
                        ),
                ),
                if (widget.canEditAvatar)
                  Positioned(
                    right: -3,
                    bottom: -2,
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: InkWell(
                        onTap: isLoading ? null : widget.onEditAvatar,
                        customBorder: const CircleBorder(),
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.camera_alt_rounded,
                            size: 17,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.fullName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.email,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 17),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.roleLabel == 'Conta de Farmácia'
                      ? Icons.storefront_rounded
                      : widget.roleLabel == 'Conta de Administrador'
                          ? Icons.shield_rounded
                          : Icons.person_rounded,
                  size: 16,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  widget.roleLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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
