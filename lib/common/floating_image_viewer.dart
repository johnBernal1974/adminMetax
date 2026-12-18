import 'package:flutter/material.dart';

class FloatingImageViewer extends StatefulWidget {
  final String imageUrl;
  final VoidCallback onClose;

  const FloatingImageViewer({
    super.key,
    required this.imageUrl,
    required this.onClose,
  });

  @override
  State<FloatingImageViewer> createState() => _FloatingImageViewerState();
}

class _FloatingImageViewerState extends State<FloatingImageViewer> {
  double left = 80;
  double top = 100;
  double width = 450;
  double height = 450;
  int rotation = 0;

  final TransformationController _controller = TransformationController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _zoom(double factor) {
    final current = _controller.value.getMaxScaleOnAxis();
    final next = (current * factor).clamp(1.0, 5.0).toDouble();

    _controller.value = Matrix4.identity()..scale(next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final maxHeight = constraints.maxHeight;

        final minWidth = maxWidth < 280 ? maxWidth : 280.0;
        final minHeight = maxHeight < 220 ? maxHeight : 220.0;

        final w = width.clamp(minWidth, maxWidth).toDouble();
        final h = height.clamp(minHeight, maxHeight).toDouble();

        final x = left.clamp(0.0, maxWidth - w).toDouble();
        final y = top.clamp(0.0, maxHeight - h).toDouble();

        return Stack(
          children: [
            Positioned(
              left: x,
              top: y,
              width: w,
              height: h,
              child: Material(
                color: Colors.black,
                elevation: 16,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Container(
                      height: 44,
                      color: const Color(0xFF263238),
                      child: Row(
                        children: [
                          Expanded(
                            child: MouseRegion(
                              cursor: SystemMouseCursors.move,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanUpdate: (details) {
                                  setState(() {
                                    left = (x + details.delta.dx)
                                        .clamp(0.0, maxWidth - w)
                                        .toDouble();

                                    top = (y + details.delta.dy)
                                        .clamp(0.0, maxHeight - h)
                                        .toDouble();
                                  });
                                },
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.open_with,
                                        color: Colors.white70,
                                        size: 18,
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Documento',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Rotar',
                            icon: const Icon(
                              Icons.rotate_right,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              setState(() {
                                rotation = (rotation + 1) % 4;
                                _controller.value = Matrix4.identity();
                              });
                            },
                          ),
                          IconButton(
                            tooltip: 'Reducir zoom',
                            icon: const Icon(
                              Icons.zoom_out,
                              color: Colors.white,
                            ),
                            onPressed: () => _zoom(0.8),
                          ),
                          IconButton(
                            tooltip: 'Aumentar zoom',
                            icon: const Icon(
                              Icons.zoom_in,
                              color: Colors.white,
                            ),
                            onPressed: () => _zoom(1.25),
                          ),
                          IconButton(
                            tooltip: 'Cerrar documento',
                            icon: const Icon(
                              Icons.close,
                              color: Colors.white,
                            ),
                            onPressed: widget.onClose,
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: InteractiveViewer(
                        transformationController: _controller,
                        minScale: 1,
                        maxScale: 5,
                        child: Center(
                          child: RotatedBox(
                            quarterTurns: rotation,
                            child: Image.network(
                              widget.imageUrl,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white54,
                                size: 48,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    MouseRegion(
                      cursor: SystemMouseCursors.resizeDownRight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (details) {
                          setState(() {
                            left = x;
                            top = y;

                            width = (w + details.delta.dx)
                                .clamp(minWidth, maxWidth - x)
                                .toDouble();

                            height = (h + details.delta.dy)
                                .clamp(minHeight, maxHeight - y)
                                .toDouble();
                          });
                        },
                        child: Container(
                          height: 26,
                          width: double.infinity,
                          color: const Color(0xFF263238),
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 8),
                          child: const Icon(
                            Icons.drag_handle,
                            color: Colors.white70,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
