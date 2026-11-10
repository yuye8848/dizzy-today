// Dizzy Today? — clickable flow prototype (fake data, no camera, no storage).
// Flow: onboarding (language -> role -> guide -> notices -> setup) ->
// home three-state check-in -> attack recording (mock) -> back-fill ->
// archive timeline -> doctor view -> attack detail with waveform -> PDF mock.
// SOS countdown mock included. English UI; real localization lands in Step 3.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

void main() => runApp(const DizzyApp());

class DizzyApp extends StatelessWidget {
  const DizzyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dizzy Today?',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      home: const Onboarding(),
    );
  }
}

// ---------- shared fake data ----------
class Attack {
  final String dateLabel;
  final int severity;
  final String trigger;
  final String recorder;
  final String triState;
  const Attack(this.dateLabel, this.severity, this.trigger, this.recorder, this.triState);
}

final List<Attack> kAttacks = [
  const Attack('Oct 28, 09:12', 4, 'Getting up', 'Family', 'Suspected nystagmus'),
  const Attack('Oct 19, 21:40', 3, 'Head turn', 'Self', 'Suspected nystagmus'),
  const Attack('Oct 03, 07:25', 5, 'Poor sleep', 'Family', 'Suspected nystagmus'),
  const Attack('Sep 21, 14:03', 2, 'Stress', 'Self', 'No nystagmus seen'),
];

// ---------- onboarding ----------
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  String role = 'patient';
  String lang = 'English';

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _langPage(),
      _rolePage(),
      _guidePage(),
      _noticesPage(),
      _setupPage(),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Welcome')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: (step + 1) / pages.length),
            const SizedBox(height: 16),
            Expanded(child: pages[step]),
            if (step < pages.length - 1)
              FilledButton(
                onPressed: () => setState(() => step++),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('Continue', style: TextStyle(fontSize: 20)),
                ),
              )
            else
              FilledButton(
                onPressed: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => HomeShell(role: role)),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('Start using Dizzy Today?', style: TextStyle(fontSize: 20)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _langPage() {
    const langs = ['English', '简体中文', 'Español', 'Português', '日本語',
      'Français', 'Deutsch', 'Italiano', '한국어', 'Русский'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Choose your language', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Voice guidance will speak this language too.'),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: langs.map((l) => RadioListTile<String>(
              title: Text(l, style: const TextStyle(fontSize: 20)),
              value: l, groupValue: lang,
              onChanged: (v) => setState(() => lang = v!),
            )).toList(),
          ),
        ),
      ],
    );
  }

  Widget _rolePage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Who will use this phone?', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        _roleCard('patient', Icons.person, 'I am the patient',
            'I record my own attacks and check in daily.'),
        _roleCard('caregiver', Icons.family_restroom, 'I am a family member',
            'I record attacks for my family member and keep the archive.'),
        const SizedBox(height: 12),
        const Text('You can switch roles anytime in Settings. Records always show who recorded them.'),
      ],
    );
  }

  Widget _roleCard(String value, IconData icon, String title, String sub) {
    final selected = role == value;
    return Card(
      color: selected ? const Color(0xFFE8EDF7) : null,
      child: ListTile(
        leading: Icon(icon, size: 36),
        title: Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        subtitle: Text(sub),
        trailing: selected ? const Icon(Icons.check_circle, color: Color(0xFF3C5488)) : null,
        onTap: () => setState(() => role = value),
        contentPadding: const EdgeInsets.all(16),
      ),
    );
  }

  Widget _guidePage() {
    final items = role == 'patient'
        ? const [
            ('1', 'Check in every day', 'One tap: Not dizzy / A bit dizzy / Attack!'),
            ('2', 'If an attack starts', 'Tap "Attack!" — recording opens at once. No forms first.'),
            ('3', 'Stay safe', 'Sit or lie down. Long-press SOS if it feels severe.'),
          ]
        : const [
            ('1', 'Hold the phone steady', 'Face the patient, keep both eyes in the frame.'),
            ('2', 'Three buttons only', 'Start, Stop, Re-record. The app talks you through it.'),
            ('3', 'After recording', 'A short form (under 60 seconds) completes the record.'),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(role == 'patient' ? 'How it works for you' : 'How recording works',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        ...items.map((it) => ListTile(
              leading: CircleAvatar(child: Text(it.$1)),
              title: Text(it.$2, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              subtitle: Text(it.$3),
            )),
      ],
    );
  }

  Widget _noticesPage() {
    const lines = [
      'This app is a recording aid. It does not diagnose anything.',
      'If there are emergency warning signs (fainting, weakness, slurred speech, worst-ever dizziness), call emergency services first.',
      'During an attack: sit or lie down, do not drive, do not walk around filming.',
      'All videos and health notes stay on this phone only. No account, no cloud.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Please note', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        ...lines.map((s) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 10),
                Expanded(child: Text(s, style: const TextStyle(fontSize: 18))),
              ]),
            )),
      ],
    );
  }

  Widget _setupPage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
        Text('One-time setup', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        SizedBox(height: 16),
        ListTile(leading: Icon(Icons.contact_emergency, size: 32),
            title: Text('Emergency contacts', style: TextStyle(fontSize: 20)),
            subtitle: Text('Add 1–3 family members (prototype: skipped)')),
        ListTile(leading: Icon(Icons.touch_app, size: 32),
            title: Text('Quick trigger', style: TextStyle(fontSize: 20)),
            subtitle: Text('Triple back-tap / lock-screen shortcut (prototype: skipped)')),
        ListTile(leading: Icon(Icons.alarm, size: 32),
            title: Text('Daily reminder', style: TextStyle(fontSize: 20)),
            subtitle: Text('Default 20:00, deadline 21:00 with 2 h grace')),
      ],
    );
  }
}

// ---------- home shell ----------
class HomeShell extends StatefulWidget {
  final String role;
  const HomeShell({super.key, required this.role});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [const HomePage(), const ArchivePage(), const LearnPage(), const SettingsPage()];
    return Scaffold(
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.folder_open), label: 'Archive'),
          NavigationDestination(icon: Icon(Icons.school), label: 'Learn'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String? todayState;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dizzy Today?')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Tue, Nov 10', style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 6),
            const Text('Dizzy today?', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Check-in streak: 12 days'),
            const SizedBox(height: 24),
            if (todayState == null) ...[
              _bigStateButton('Not dizzy', const Color(0xFF4DBBD5), () => setState(() => todayState = 'none')),
              _bigStateButton('A bit dizzy', const Color(0xFFE8A13A), () => _mildLog(context)),
              _bigStateButton('Attack!', const Color(0xFFE64B35), () => _startRecording(context)),
            ] else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    todayState == 'none' ? 'Checked in: not dizzy today. See you tomorrow.' : 'Saved to your archive.',
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
              ),
            const Spacer(),
            OutlinedButton.icon(
              onLongPress: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SosPage())),
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Long-press to arm the safety countdown (prototype).'))),
              icon: const Icon(Icons.sos, color: Color(0xFFE64B35)),
              label: const Text('SOS — long press if this attack is severe',
                  style: TextStyle(fontSize: 17, color: Color(0xFFE64B35))),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bigStateButton(String label, Color color, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FilledButton(
        style: FilledButton.styleFrom(
            backgroundColor: color,
            padding: const EdgeInsets.symmetric(vertical: 22)),
        onPressed: onTap,
        child: Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      ),
    );
  }

  void _mildLog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('A bit dizzy — 30-second note', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('How strong?  (slider placeholder)'),
            Slider(value: 2, min: 1, max: 5, divisions: 4, onChanged: (_) {}),
            const Text('Possible trigger:'),
            Wrap(spacing: 8, children: const [
              Chip(label: Text('Poor sleep')), Chip(label: Text('Stress')),
              Chip(label: Text('Skipped meal')), Chip(label: Text('Weather')),
            ]),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                setState(() => todayState = 'mild');
              },
              child: const Text('Save', style: TextStyle(fontSize: 19)),
            ),
          ],
        ),
      ),
    );
  }

  void _startRecording(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const RecordPage()))
        .then((saved) {
      if (saved == true) setState(() => todayState = 'attack');
    });
  }
}

// ---------- recording (mock) ----------
class RecordPage extends StatefulWidget {
  const RecordPage({super.key});
  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  bool recording = false;
  int seconds = 0;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    if (!recording) {
      setState(() {
        recording = true;
        seconds = 0;
      });
      timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => seconds++));
    } else {
      timer?.cancel();
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const BackfillPage()))
          .then((saved) => Navigator.of(context).pop(saved));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recording — caregiver mode')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF222831),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Center(
                  child: Text('(camera preview — mock)\nKeep both eyes in the frame',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 18)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: const [
                Chip(avatar: Icon(Icons.check_circle, color: Colors.green), label: Text('Eyes in frame')),
                Chip(avatar: Icon(Icons.check_circle, color: Colors.green), label: Text('Light OK')),
                Chip(avatar: Icon(Icons.check_circle, color: Colors.green), label: Text('Steady')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              recording ? 'Recording… 00:${seconds.toString().padLeft(2, '0')}  ·  Look straight… now left… now right…'
                  : 'Voice guidance will talk you through the gaze steps.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: recording ? Colors.grey : const Color(0xFFE64B35),
                  padding: const EdgeInsets.symmetric(vertical: 20)),
              onPressed: _toggle,
              child: Text(recording ? 'STOP' : 'START',
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            ),
            TextButton(onPressed: recording ? _toggle : null, child: const Text('Re-record')),
          ],
        ),
      ),
    );
  }
}

class BackfillPage extends StatelessWidget {
  const BackfillPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Complete this record (≤60 s)')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('How long did it last?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, children: const [
            Chip(label: Text('< 1 min')), Chip(label: Text('1–5 min')),
            Chip(label: Text('5–20 min')), Chip(label: Text('> 20 min')),
          ]),
          const SizedBox(height: 16),
          const Text('What may have triggered it?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, children: const [
            Chip(label: Text('Getting up')), Chip(label: Text('Head turn')),
            Chip(label: Text('Stress')), Chip(label: Text('Poor sleep')), Chip(label: Text('Diet')),
          ]),
          const SizedBox(height: 16),
          const Text('Other symptoms?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, children: const [
            Chip(label: Text('Tinnitus')), Chip(label: Text('Ear fullness')),
            Chip(label: Text('Hearing change')), Chip(label: Text('Nausea')), Chip(label: Text('Headache')),
          ]),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Save to archive', style: TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- archive ----------
class ArchivePage extends StatelessWidget {
  const ArchivePage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Attack archive')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('This month: 2 attacks · 6 dizzy days · 24 check-ins\nTop triggers: getting up, poor sleep',
                  style: TextStyle(fontSize: 17)),
            ),
          ),
          const SizedBox(height: 8),
          ...kAttacks.map((a) => Card(
                child: ListTile(
                  leading: const Icon(Icons.video_file, size: 34),
                  title: Text(a.dateLabel, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  subtitle: Text('Severity ${a.severity}/5 · ${a.trigger} · Recorded by: ${a.recorder}\n${a.triState}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => AttackDetail(attack: a))),
                ),
              )),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DoctorView())),
            icon: const Icon(Icons.medical_services),
            label: const Text('Show to my doctor', style: TextStyle(fontSize: 19)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PdfPreview())),
            child: const Text('Export visit report (PDF)'),
          ),
        ],
      ),
    );
  }
}

class AttackDetail extends StatelessWidget {
  final Attack attack;
  const AttackDetail({super.key, required this.attack});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(attack.dateLabel)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            height: 190,
            decoration: BoxDecoration(color: const Color(0xFF222831), borderRadius: BorderRadius.circular(12)),
            child: const Center(
                child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 64)),
          ),
          const SizedBox(height: 16),
          const Text('Eye-movement waveform (assisted record — not a diagnosis)',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Container(
            height: 120,
            decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
            child: CustomPaint(painter: WavePainter(), child: const SizedBox.expand()),
          ),
          const SizedBox(height: 6),
          Text('Screening mark: ${attack.triState} · Beats: 14 · Fast phase: left'),
          const SizedBox(height: 16),
          Text('Severity: ${attack.severity}/5\nTrigger: ${attack.trigger}\nRecorded by: ${attack.recorder}\nSymptoms: nausea, tinnitus\nMedication taken: (recorded, none listed)'),
        ],
      ),
    );
  }
}

class WavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF3C5488)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    final mid = size.height / 2;
    path.moveTo(0, mid);
    // sawtooth-like nystagmus trace: slow drift + fast reset
    double x = 0;
    while (x < size.width) {
      final slowEnd = x + 26;
      path.lineTo(slowEnd, mid - 22 * math.sin((x / size.width) * math.pi));
      path.lineTo(slowEnd + 4, mid + 18);
      x = slowEnd + 4;
    }
    canvas.drawPath(path, paint);
    final hl = Paint()..color = const Color(0x33E64B35);
    canvas.drawRect(Rect.fromLTWH(size.width * 0.3, 0, size.width * 0.35, size.height), hl);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------- doctor view + PDF ----------
class DoctorView extends StatelessWidget {
  const DoctorView({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('For your doctor')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Last 3 months', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('9 attacks · 21 dizzy days · check-in adherence 92%',
              style: TextStyle(fontSize: 20)),
          const Divider(height: 32),
          ...kAttacks.map((a) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${a.dateLabel} — severity ${a.severity}/5',
                    style: const TextStyle(fontSize: 20)),
                subtitle: Text('${a.trigger} · ${a.triState} · recorded by ${a.recorder.toLowerCase()}',
                    style: const TextStyle(fontSize: 16)),
                trailing: const Icon(Icons.play_circle_outline, size: 34),
                onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => AttackDetail(attack: a))),
              )),
        ],
      ),
    );
  }
}

class PdfPreview extends StatelessWidget {
  const PdfPreview({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Visit report (PDF preview)')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
            child: const Text(
              'Dizzy Today? — Visit report\n\nOverview: frequency curve, trigger mix, severity trend (page 1)\nThen: attack by attack — waveform + key frames + structured history\n\nEmergency info: diagnoses / regular medication / allergies / clinician',
              style: TextStyle(fontSize: 17),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Prototype: share sheet would open here.'))),
            icon: const Icon(Icons.share),
            label: const Text('Share report', style: TextStyle(fontSize: 19)),
          ),
        ],
      ),
    );
  }
}

// ---------- SOS ----------
class SosPage extends StatefulWidget {
  const SosPage({super.key});
  @override
  State<SosPage> createState() => _SosPageState();
}

class _SosPageState extends State<SosPage> {
  int left = 20 * 60;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left > 0) setState(() => left--);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mm = (left ~/ 60).toString().padLeft(2, '0');
    final ss = (left % 60).toString().padLeft(2, '0');
    return Scaffold(
      backgroundColor: const Color(0xFFFFF3E0),
      appBar: AppBar(title: const Text('Safety countdown')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Sit or lie down somewhere safe.', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('If you do not confirm you are OK before the countdown ends, this phone will loudly alert and guide a one-tap help message (with your location) to your emergency contacts.'),
            const SizedBox(height: 24),
            Center(child: Text('$mm:$ss', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.bold))),
            const Spacer(),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  padding: const EdgeInsets.symmetric(vertical: 20)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('I am OK now', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- learn + settings ----------
class LearnPage extends StatelessWidget {
  const LearnPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Learn')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          ListTile(leading: Icon(Icons.videocam), title: Text('Record a usable video — 60-second guide for family'),
              subtitle: Text('How-to guide')),
          ListTile(leading: Icon(Icons.health_and_safety), title: Text('Staying safe during an attack'),
              subtitle: Text('Fall prevention')),
          ListTile(leading: Icon(Icons.warning_amber), title: Text('Red flags — when to call emergency services'),
              subtitle: Text('Education, not triage')),
          ListTile(leading: Icon(Icons.info_outline), title: Text('Notices'),
              subtitle: Text('What this app does and does not do')),
        ],
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: const [
          ListTile(leading: Icon(Icons.swap_horiz), title: Text('Role'), subtitle: Text('Patient / Family member — tap to switch')),
          ListTile(leading: Icon(Icons.language), title: Text('Language'), subtitle: Text('English (10 languages available)')),
          ListTile(leading: Icon(Icons.contact_emergency), title: Text('Emergency contacts'), subtitle: Text('1–3 family members')),
          ListTile(leading: Icon(Icons.pause_circle), title: Text('Pause mode'), subtitle: Text('Pause check-ins while in hospital or travelling')),
          ListTile(leading: Icon(Icons.storage), title: Text('Storage'), subtitle: Text('All data on this device only')),
        ],
      ),
    );
  }
}
