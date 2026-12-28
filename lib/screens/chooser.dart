import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../auth.dart';
import '../main.dart' show accent, bg, surface;
import '../modes.dart';
import 'player.dart';

/// Belépés után: mit szeretnél? E-könyvek / Médiaközpont / Okosotthon. Jog vagy kapcsolat hiányában a kártya szürke.
class ModeChooser extends StatelessWidget {
  const ModeChooser({super.key});

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AuthState>();
    String? why(String perm) => !(a.me?.can(perm) ?? false) ? 'Ehhez nincs jogosultságod' : a.offline ? 'Nincs kapcsolat a szerverrel' : null;
    return Scaffold(
      bottomNavigationBar: const MiniPlayer(),
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1E05), bg], stops: [0, .5])),
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: a.refreshMe,
            child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
              Row(children: [
                const Expanded(child: Text('Mit szeretnél?', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -.5))),
                IconButton(tooltip: 'Kijelentkezés', onPressed: a.logout, icon: const Icon(Icons.logout, color: Colors.white54)),
              ]),
              const SizedBox(height: 20),
              const _ModeCard(AppMode.books, 'Könyvek', 'E-könyvek és hangoskönyvek', Icons.auto_stories, [Color(0xFFE5A00D), Color(0xFF7C4A03)], null),
              _ModeCard(AppMode.media, 'Médiaközpont', 'Filmek és sorozatok', Icons.movie_rounded, const [Color(0xFF7C3AED), Color(0xFF2E1065)], why('library.read')),
              _ModeCard(AppMode.home, 'Okosotthon', 'Home Assistant vezérlés', Icons.home_rounded, const [Color(0xFF0EA5E9), Color(0xFF0C4A6E)], why('home.access')),
              if (a.me?.can('system.configure') ?? false) // csak admin látja
                _ModeCard(AppMode.files, 'Fájlok', 'Letöltött fájlok a telefonra', Icons.folder_rounded, const [Color(0xFF059669), Color(0xFF064E3B)], why('system.configure')),
              if (a.offline)
                Center(child: TextButton.icon(onPressed: a.refreshMe, icon: const Icon(Icons.refresh), label: const Text('Kapcsolódás újra'))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final AppMode mode;
  final String title, subtitle;
  final IconData icon;
  final List<Color> colors;
  final String? disabled; // miért nem elérhető
  const _ModeCard(this.mode, this.title, this.subtitle, this.icon, this.colors, this.disabled);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Opacity(
          opacity: disabled == null ? 1 : .45,
          child: Material(
            color: surface,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors)),
              child: InkWell(
                onTap: disabled == null
                    ? () => appMode.value = mode
                    : () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$disabled.'))),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
                  child: Row(children: [
                    Icon(icon, size: 46),
                    const SizedBox(width: 18),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(disabled ?? subtitle, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                    ])),
                    Icon(disabled == null ? Icons.chevron_right_rounded : Icons.lock_outline_rounded, size: 28),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Alsó sávos „Váltás” elem: vissza a választóhoz.
const switchDestination = NavigationDestination(icon: Icon(Icons.apps_rounded, color: accent), label: 'Váltás');
