import 'package:material_ui/material_ui.dart';

import '../../logic/race_controller.dart';
import 'leaderboard_screen.dart';
import 'simulation_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final RaceController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Fórmula Uno · Telemetría'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Center(
                  child: Badge.count(
                    count: widget.controller.pendingCount,
                    isLabelVisible: widget.controller.pendingCount > 0,
                    child: const Icon(Icons.cloud_upload_outlined),
                  ),
                ),
              ),
            ],
          ),
          body: IndexedStack(
            index: _tabIndex,
            children: [
              SimulationScreen(controller: widget.controller),
              LeaderboardScreen(controller: widget.controller),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (index) {
              setState(() => _tabIndex = index);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.sports_motorsports_outlined),
                selectedIcon: Icon(Icons.sports_motorsports),
                label: 'Simulación',
              ),
              NavigationDestination(
                icon: Icon(Icons.leaderboard_outlined),
                selectedIcon: Icon(Icons.leaderboard),
                label: 'Leaderboard',
              ),
            ],
          ),
        );
      },
    );
  }
}
