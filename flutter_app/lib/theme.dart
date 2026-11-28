import 'package:flutter/material.dart';

const Color kBg = Color(0xFF171D30);
const Color kPanel = Color(0xFF232E49);
const Color kInset = Color(0xFF17213A);
const Color kBorder = Color(0xFF34415B);
const Color kText = Color(0xFFECF2FA);
const Color kMuted = Color(0xFF98A8C0);
const Color kBlue = Color(0xFF4DA6FF);
const Color kGreen = Color(0xFF57D49A);
const Color kEffectPanel = Color(0xFF26324D);
const Color kEffectCenter = Color(0xFF0D1523);

ThemeData appTheme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: kBg,
      colorScheme: const ColorScheme.dark(
        primary: kBlue,
        surface: kPanel,
        onSurface: kText,
      ),
      fontFamily: 'Microsoft YaHei',
      textTheme: const TextTheme(
        bodyMedium: TextStyle(fontSize: 13, color: kText),
        bodySmall: TextStyle(fontSize: 11, color: kMuted),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kText),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: kInset,
        contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: kBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: kBorder)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: kBlue)),
        labelStyle: const TextStyle(fontSize: 11, color: kMuted),
        hintStyle: const TextStyle(fontSize: 11, color: kMuted),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF284D76),
          foregroundColor: const Color(0xFFA5D5FF),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          textStyle: const TextStyle(fontSize: 11),
        ),
      ),
    );
