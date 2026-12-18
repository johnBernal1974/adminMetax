import 'dart:html' as html;
import 'package:flutter/material.dart';

class ZoomGlobal extends StatefulWidget {
  final Widget child;

  const ZoomGlobal({
    super.key,
    required this.child,
  });

  @override
  State<ZoomGlobal> createState() => _ZoomGlobalState();
}

class _ZoomGlobalState extends State<ZoomGlobal> {
  double _zoom = 1.0;

  @override
  void initState() {
    super.initState();

    html.window.addEventListener(
      'metax-zoom',
      _procesarZoom,
    );
  }

  void _procesarZoom(html.Event event) {
    if (!mounted || event is! html.CustomEvent) return;

    switch (event.detail) {
      case 'aumentar':
        _cambiarZoom(_zoom + 0.05);
        break;

      case 'reducir':
        _cambiarZoom(_zoom - 0.05);
        break;

      case 'restablecer':
        _cambiarZoom(1.0);
        break;
    }
  }

  void _cambiarZoom(double valor) {
    final nuevoZoom = valor.clamp(0.7, 1.3).toDouble();

    if (nuevoZoom == _zoom) return;

    setState(() {
      _zoom = nuevoZoom;
    });
  }

  @override
  void dispose() {
    html.window.removeEventListener(
      'metax-zoom',
      _procesarZoom,
    );

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth / _zoom;
        final alto = constraints.maxHeight / _zoom;

        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: ancho,
            maxWidth: ancho,
            minHeight: alto,
            maxHeight: alto,
            child: Transform.scale(
              scale: _zoom,
              alignment: Alignment.topLeft,
              transformHitTests: true,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  size: Size(ancho, alto),
                ),
                child: widget.child,
              ),
            ),
          ),
        );
      },
    );
  }
}