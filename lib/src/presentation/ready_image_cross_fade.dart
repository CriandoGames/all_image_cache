import 'package:flutter/widgets.dart';

/// Internal implicit crossfade mounted only after renderable image content is
/// ready. It owns no controller, stream, timer, or image bytes.
class ReadyImageCrossFade extends StatefulWidget {
  const ReadyImageCrossFade({
    super.key,
    required this.image,
    required this.placeholder,
    required this.fadeInDuration,
    required this.fadeOutDuration,
    required this.fadeInCurve,
    required this.fadeOutCurve,
  });

  final Widget image;
  final Widget placeholder;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final Curve fadeInCurve;
  final Curve fadeOutCurve;

  @override
  State<ReadyImageCrossFade> createState() => _ReadyImageCrossFadeState();
}

class _ReadyImageCrossFadeState extends State<ReadyImageCrossFade> {
  var _imageVisible = false;
  var _placeholderVisible = true;
  var _imageFadeComplete = false;
  var _placeholderFadeComplete = false;
  var _transitionComplete = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _imageVisible = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_transitionComplete) return widget.image;

    return Stack(
      fit: StackFit.passthrough,
      alignment: Alignment.center,
      children: [
        if (_placeholderVisible)
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _imageVisible ? 0 : 1,
              duration: widget.fadeOutDuration,
              curve: widget.fadeOutCurve,
              onEnd: () {
                if (!_imageVisible || !mounted) return;
                setState(() {
                  _placeholderVisible = false;
                  _placeholderFadeComplete = true;
                  _transitionComplete = _imageFadeComplete;
                });
              },
              child: widget.placeholder,
            ),
          ),
        AnimatedOpacity(
          opacity: _imageVisible ? 1 : 0,
          duration: widget.fadeInDuration,
          curve: widget.fadeInCurve,
          onEnd: () {
            if (!_imageVisible || !mounted) return;
            setState(() {
              _imageFadeComplete = true;
              _transitionComplete = _placeholderFadeComplete;
            });
          },
          child: widget.image,
        ),
      ],
    );
  }
}
