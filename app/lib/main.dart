import 'package:flutter/material.dart' hide Page;

import 'ai.dart';
import 'history.dart';
import 'interviews.dart';
import 'judge.dart';
import 'look.dart';
import 'parts.dart';
import 'prep.dart';
import 'slides.dart';
import 'speak.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  loadPrep();
  KeyStore.load().then((a) => access.value = a);
  runApp(const PitchCoach());
}

class PitchCoach extends StatelessWidget {
  const PitchCoach({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pitch Coach',
        debugShowCheckedModeBanner: false,
        theme: Look.theme(Brightness.light),
        darkTheme: Look.theme(Brightness.dark),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;
  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: Look.of(context).paper,
          scrolledUnderElevation: 0,
          title: Text('Pitch Coach', style: Theme.of(context).textTheme.titleMedium),
          actions: [
            ValueListenableBuilder(
              valueListenable: access,
              builder: (context, a, _) => TextButton(onPressed: () => openKeySheet(context), child: Text(a == null ? 'Add your key' : '${a.provider.title} key added')),
            ),
            const SizedBox(width: 8),
          ],
        ),
        // Leaving a tab stops its recording, so the microphone is never on out of sight.
        body: switch (_tab) {
          0 => SpeakScreen(toPrep: () => _go(1)),
          1 => PrepScreen(practise: () => _go(0), interview: () => _go(2)),
          2 => JudgeScreen(toPrep: () => _go(1)),
          3 => SlidesScreen(toJudge: () => _go(2)),
          _ => const HistoryScreen(),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _go,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.mic_none), label: 'Speak'),
            NavigationDestination(icon: Icon(Icons.checklist), label: 'Prep'),
            NavigationDestination(icon: Icon(Icons.forum_outlined), label: 'Q&A'),
            NavigationDestination(icon: Icon(Icons.slideshow), label: 'Slides'),
            NavigationDestination(icon: Icon(Icons.show_chart), label: 'History'),
          ],
        ),
      );
}
