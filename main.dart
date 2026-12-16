import 'package:flutter/material.dart';
import 'package:notevoix/choeur.dart';
import 'package:notevoix/eleve.dart';
import 'package:notevoix/exercices.dart';
import 'package:url_launcher/url_launcher.dart';

const orange = Color(0xFFD9560F);
const prune = Color(0xFF3B1F4A);
const gold = Color(0xFFF5B83D);
const rouge = Color(0xFFC8372D);
const creme = Color(0xFFFFF6EA);

void main() => runApp(const NoteVoixApp());

class NoteVoixApp extends StatelessWidget {
  const NoteVoixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NoteVoix',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: orange,
          primary: orange,
          secondary: gold,
          surface: creme,
        ),
        scaffoldBackgroundColor: creme,
        appBarTheme: const AppBarTheme(
          backgroundColor: prune,
          foregroundColor: creme,
        ),
      ),
      home: const HomePage(),
    );
  }
}

class LogoMark extends StatelessWidget {
  final double size;
  const LogoMark({super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(size, size), painter: _LogoPainter());
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 64;
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, s.width, s.height),
        Radius.circular(16 * k),
      ),
      Paint()..color = prune,
    );
    final line = Paint()
      ..color = creme
      ..strokeWidth = 1.5 * k;
    for (final y in [20.0, 27.0, 34.0, 41.0, 48.0]) {
      c.drawLine(Offset(10 * k, y * k), Offset(54 * k, y * k), line);
    }
    final o = Paint()..color = orange;
    c.save();
    c.translate(25 * k, 41 * k);
    c.rotate(-0.35);
    c.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 12 * k, height: 9 * k),
      o,
    );
    c.restore();
    c.drawLine(
      Offset(30 * k, 39 * k),
      Offset(30 * k, 14 * k),
      Paint()
        ..color = orange
        ..strokeWidth = 2.5 * k
        ..strokeCap = StrokeCap.round,
    );
    final w = Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5 * k
      ..strokeCap = StrokeCap.round;
    for (final r in [6.0, 12.0, 18.0]) {
      c.drawArc(
        Rect.fromCircle(center: Offset(36 * k, 34 * k), radius: r * k),
        -0.9,
        1.8,
        false,
        w,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const LogoMark(size: 34),
            const SizedBox(width: 10),
            RichText(
              text: const TextSpan(
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                children: [
                  TextSpan(text: 'Note', style: TextStyle(color: creme)),
                  TextSpan(text: 'Voix', style: TextStyle(color: gold)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'À propos',
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AboutPage()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Fredonne une mélodie : NoteVoix l’écrit sur une portée, avec le solfège, et te la fait réécouter. Entraîne aussi ta voix pour chanter plus juste.',
            style: TextStyle(fontSize: 16, color: prune, height: 1.4),
          ),
          const SizedBox(height: 18),
          MenuCard(
            color: orange,
            icon: Icons.mic,
            title: 'Élève / Musicien',
            subtitle: 'Fredonner, partition, solfège, écoute',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ElevePage()),
            ),
          ),
          MenuCard(
            color: prune,
            icon: Icons.graphic_eq,
            title: 'Exercices de voix',
            subtitle: 'Chanter juste : une note, la gamme',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ExercicesPage()),
            ),
          ),
          MenuCard(
            color: rouge,
            icon: Icons.groups,
            title: 'Chorale',
            subtitle: 'Ta voix, ou la partition à quatre voix',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ChoralePage()),
            ),
          ),
        ],
      ),
    );
  }
}

class MenuCard extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const MenuCard({
    super.key,
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(icon, size: 36, color: creme),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: creme,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(fontSize: 14, color: creme),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: creme),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const nom = 'Gouhizoun Adonaï';
  static const _telephone = '2290196908130';
  static const email = 'genieideepromotion@gmail.com';

  Future<void> _ouvrir(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('À propos')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Center(child: LogoMark(size: 88)),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'NoteVoix',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: prune,
              ),
            ),
          ),
          const Center(child: Text('Version 2.0.2')),
          const SizedBox(height: 24),
          const Text(
            'Développeur',
            style: TextStyle(
              fontSize: 14,
              color: orange,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            nom,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: prune,
            ),
          ),
          const SizedBox(height: 4),
          const Text(email),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => _ouvrir('https://wa.me/$_telephone'),
            icon: const Icon(Icons.chat),
            label: const Text('WhatsApp'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _ouvrir('tel:+$_telephone'),
            icon: const Icon(Icons.call),
            label: const Text('Appeler'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _ouvrir('mailto:$email'),
            icon: const Icon(Icons.email),
            label: const Text('E-mail'),
          ),
        ],
      ),
    );
  }
}
