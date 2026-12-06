import 'package:flutter/material.dart';

class BoothFilter {
  final String id;
  final String name;
  final List<double>? matrix;
  final String cssFilter;
  final double vignette;
  final double softLift;

  const BoothFilter({
    required this.id,
    required this.name,
    required this.matrix,
    required this.cssFilter,
    this.vignette = 0.0,
    this.softLift = 0.0,
  });

  bool get isOriginal =>
      matrix == null && vignette == 0.0 && softLift == 0.0;

  ColorFilter get colorFilter => matrix == null
      ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
      : ColorFilter.matrix(matrix!);
}

const filters = <BoothFilter>[
  BoothFilter(
    id: 'original',
    name: 'Original',
    matrix: null,
    cssFilter: 'none',
  ),
  BoothFilter(
    id: 'vintage',
    name: 'Vintage',
    matrix: [
      0.58, 0.36, 0.08, 0, 8,
      0.18, 0.68, 0.10, 0, 4,
      0.12, 0.24, 0.50, 0, 2,
      0, 0, 0, 1, 0,
    ],
    cssFilter: 'sepia(0.58) contrast(1.06) brightness(0.98) saturate(0.88)',
    vignette: 0.28,
  ),
  BoothFilter(
    id: 'bw',
    name: 'Black & White',
    matrix: [
      0.244, 0.822, 0.083, 0, -18,
      0.244, 0.822, 0.083, 0, -18,
      0.244, 0.822, 0.083, 0, -18,
      0, 0, 0, 1, 0,
    ],
    cssFilter: 'grayscale(1) contrast(1.15) brightness(1.02)',
  ),
  BoothFilter(
    id: 'warm',
    name: 'Warm',
    matrix: [
      1.10, 0.06, 0.00, 0, 10,
      0.02, 1.02, 0.00, 0, 6,
      0.00, 0.00, 0.86, 0, -4,
      0, 0, 0, 1, 0,
    ],
    cssFilter: 'sepia(0.24) saturate(1.22) brightness(1.03) hue-rotate(-5deg)',
  ),
  BoothFilter(
    id: 'soft',
    name: 'Soft',
    matrix: [
      0.90, 0.04, 0.02, 0, 22,
      0.02, 0.88, 0.03, 0, 18,
      0.02, 0.02, 0.90, 0, 22,
      0, 0, 0, 1, 0,
    ],
    cssFilter: 'brightness(1.07) contrast(0.88) saturate(0.92)',
    softLift: 0.12,
  ),
  BoothFilter(
    id: 'retro',
    name: 'Retro',
    matrix: [
      1.04, 0.04, -0.02, 0, 14,
      -0.02, 0.98, 0.06, 0, 12,
      0.04, 0.02, 0.84, 0, 20,
      0, 0, 0, 1, 0,
    ],
    cssFilter: 'contrast(1.12) saturate(1.16) sepia(0.22) brightness(0.98)',
    vignette: 0.22,
  ),
];
