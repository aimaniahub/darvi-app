import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/l10n/app_localizations.dart';
import '../core/state/app_cubit.dart';
import 'app_dependencies.dart';
import 'app_scope.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';

class DarviAppBootstrap extends StatefulWidget {
  const DarviAppBootstrap({super.key});

  @override
  State<DarviAppBootstrap> createState() => _DarviAppBootstrapState();
}

class _DarviAppBootstrapState extends State<DarviAppBootstrap> {
  late Future<AppDependencies> _depsFuture;
  AppDependencies? _resolvedDeps;

  @override
  void initState() {
    super.initState();
    _depsFuture = AppDependencies.create().then((deps) {
      _resolvedDeps = deps;
      return deps;
    });
  }

  @override
  void dispose() {
    _resolvedDeps?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppDependencies>(
      future: _depsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: Color(0xFFF6F6F3),
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF135D44)),
                    SizedBox(height: 16),
                    Text(
                      'Darvi Group Agri Tech',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1A1D1E),
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Connecting to Supabase...',
                      style: TextStyle(fontSize: 13, color: Color(0xFF5A6569)),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: const Color(0xFFF6F6F3),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: Color(0xFFBC3A3A)),
                      const SizedBox(height: 16),
                      const Text(
                        'Initialization Error',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        snapshot.error.toString(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF5A6569)),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _depsFuture = AppDependencies.create().then((deps) {
                              _resolvedDeps = deps;
                              return deps;
                            });
                          });
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return MiniPosRoot(dependencies: snapshot.data!);
      },
    );
  }
}

class MiniPosRoot extends StatefulWidget {
  const MiniPosRoot({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  State<MiniPosRoot> createState() => _MiniPosRootState();
}

class _MiniPosRootState extends State<MiniPosRoot> {
  late final AppRouter _appRouter;

  @override
  void initState() {
    super.initState();
    _appRouter = AppRouter(widget.dependencies);
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      dependencies: widget.dependencies,
      child: BlocProvider<AppCubit>.value(
        value: widget.dependencies.appCubit,
        child: BlocBuilder<AppCubit, AppState>(
          builder: (context, appState) {
            return MaterialApp.router(
              title: 'Darvi Group Agri Tech',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              locale: Locale(appState.settings.language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              routerConfig: _appRouter.router,
            );
          },
        ),
      ),
    );
  }
}
