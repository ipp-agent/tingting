import 'package:flutter/material.dart';

import 'services/app_controller.dart';
import 'ui/app_scope.dart';
import 'ui/home_page.dart';

class TingshuApp extends StatelessWidget {
  const TingshuApp({Key? key, required this.controller}) : super(key: key);

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: MaterialApp(
        title: '拾音听书',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: false,
          primarySwatch: Colors.teal,
          brightness: Brightness.light,
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          bottomNavigationBarTheme: const BottomNavigationBarThemeData(
            selectedItemColor: Colors.teal,
            unselectedItemColor: Colors.grey,
          ),
        ),
        home: const HomePage(),
      ),
    );
  }
}
