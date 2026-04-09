import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:porcupine_flutter/porcupine_manager.dart';
import 'package:porcupine_flutter/porcupine_error.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:just_audio/just_audio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:proximity_sensor/proximity_sensor.dart';
import 'package:gal/gal.dart';
import 'memory_db.dart';

// API Keys — 從 .env 或 compile-time 環境變數讀取，不要硬寫
const String _groqKey = String.fromEnvironment('GROQ_API_KEY', defaultValue: '');
const String _picoKey = String.fromEnvironment('PICO_ACCESS_KEY', defaultValue: '');
const String _whisperModel = 'whisper-large-v3-turbo';
const String _chatModel = 'llama-3.3-70b-versatile';
// Gemini API Key（填入後：LLM 優先用 Gemini Flash；STT 備援也用 Gemini multimodal）
const String _geminiKey = '';
const String _geminiChatModel = 'gemini-2.0-flash';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );
  runApp(const EveApp());
}

class EveApp extends StatelessWidget {
  const EveApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '小咪',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: Colors.black),
      home: const EveScreen(),
    );
  }
}

enum SenseLevel { L0, L1, L2 }

enum EveState { idle, listening, thinking, speaking }

enum EveExpression { normal, happy, bored, surprised, smug, love, sleeping, bigSmile, angry, crying, tongue }

class EveScreen extends StatefulWidget {
  const EveScreen({super.key});
  @override
  State<EveScreen> createState() => _EveScreenState();
}

class _EveScreenState extends State<EveScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  // 只有黑色瞳孔會眨眼
  late AnimationController _blinkController;
  late Animation<double> _blinkAnimation;

  late AnimationController _glowController;
  late Animation<double> _glowAnimation;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // 瞳孔移動（含人臉追蹤）
  late AnimationController _eyeMoveController;
  late Animation<Offset> _eyeMoveAnimation;

  EveState _eveState = EveState.idle;
  String _statusText = '說「小咪」叫我';

  final AudioRecorder _recorder = AudioRecorder();
  final FlutterTts _tts = FlutterTts();
  final List<Map<String, String>> _chatHistory = [];
  PorcupineManager? _porcupineManager;
  final Random _random = Random();

  CameraController? _cameraController;
  FaceDetector? _faceDetector;
  bool _cameraReady = false;
  bool _processingFrame = false;

  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isMusicPlaying = false;
  bool _isLooping = false;

  bool _isRecording = false;
  bool _isBusy = false;
  bool _isWakeWordActive = false;
  Offset _lastFaceOffset = Offset.zero;
  Timer? _blinkTimer;
  Timer? _silenceTimer;
  Timer? _amplitudeTimer;
  Timer? _eyeWanderTimer;
  Timer? _expressionTimer;
  int _silenceCount = 0;
  int _speechCount = 0;
  EveExpression _expression = EveExpression.normal;
  EveExpression _prevExpression = EveExpression.normal;

  // 笑臉鏡像
  double _lastSmile = 0.0;       // 指數移動平均後的笑容強度
  bool _faceMirrorActive = false; // 目前是否由相機笑臉驅動表情

  // 主動說話計時器（閒置 4 分鐘後小咪主動開口）
  Timer? _proactiveTimer;

  // STT 備援喚醒詞（Porcupine 失效時自動切換）
  final stt.SpeechToText _sttWakeWord = stt.SpeechToText();
  bool _sttWakeWordAvailable = false;
  bool _sttListening = false;

  // 記憶系統
  int _memoryCount = 0;

  // 攝影機節電（只在對話期間開啟串流）
  bool _cameraStreaming = false;
  bool _cameraProcessing = true;   // false = 省電模式，忽略畫面但不停串流（避免叮咚聲）
  Timer? _cameraIdleTimer;

  // 靜音模式（關閉主動說話計時器）
  bool _silentMode = false;

  // ── 三層感測架構 ───────────────────────────────────────────────
  SenseLevel _senseLevel = SenseLevel.L1;
  Timer? _senseLevelTimer;              // L1→L0 60 秒無互動倒數
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<dynamic>? _proximitySub;
  bool _isNear = false;                 // 近接感測器：物體靠近
  bool _isFlat = false;                 // 手機平放
  int _stillFrames = 0;                 // 靜止偵測 debounce 計數
  int _motionFrames = 0;                // 動作偵測 debounce 計數
  DateTime _lastMotionTime = DateTime.now();
  late AnimationController _eyeCloseController;  // 睡眠閉眼動畫（800ms）
  late Animation<double> _eyeCloseAnimation;

  // 頭部微旋轉
  late AnimationController _headTiltController;
  late Animation<double> _headTiltAnimation;
  Timer? _headTiltTimer;
  double _headTilt = 0.0;

  // 鬍子動畫
  // (whisker removed — EVE style has no whiskers)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAnimations();
    _initTts();
    _startIdleBlink();
    _startEyeWander();
    _startIdleExpressions();
    _requestPermissionsAndInit();
    _loadMemoryCount();
    _resetMemoryOnce();
    // 啟動三層感測（L1 起始）
    _startMotionSensors();
    _startProximitySensor();
    _resetSenseLevelTimer();
    _startIdleHeadTilt();
  }

  // 關鍵字 + emoji → 表情對應
  EveExpression _detectExpression(String text) {
    const love = [
      '愛你', '喜歡你', '愛慕', '心動', '好喜歡', '愛心',
      '😍', '🥰', '💕', '💗', '💖', '💝', '❤️‍🔥', '💓', '💞',
    ];
    const happy = [
      '開心', '高興', '哈哈', '笑', '棒', '太好了', '真好', '厲害', '好耶', '讚', '成功',
      '😊', '😄', '😁', '😂', '🤣', '😆', '😃', '😀', '🤗', '😋', '🎉', '❤️', '💕', '👍',
    ];
    const bored = [
      '無聊', '沒意思', '唉', '算了', '隨便', '煩', '好累', '沒勁',
      '😑', '😒', '🙄', '😴', '😪', '🥱', '😐', '💤',
    ];
    const surprised = [
      '天啊', '什麼', '哇', '驚訝', '真的嗎', '不會吧', '嗯哼', '哇哦',
      '😱', '😲', '😮', '🤯', '😳', '🙀', '😨', '😧', '❗', '‼️',
    ];
    const smug = [
      '當然', '沒問題', '包在我身上', '放心', '我早就', '輕鬆', '交給我',
      '😏', '😎', '🤓', '😌', '🤭', '💪', '😼',
    ];
    const bigSmile = [
      '太開心了', '超棒', '超讚', '超級', '太厲害', '大勝利', '好好笑', '笑死',
      '🤣', '😂', '😆', '🤪', '🎊', '🥳', '✨',
    ];
    const angry = [
      '生氣', '氣死', '可惡', '混蛋', '討厭', '怒', '不爽', '煩死',
      '😡', '🤬', '😤', '💢', '👊',
    ];
    const crying = [
      '好難過', '好傷心', '嗚嗚', '哭', '淚', '心痛', '捨不得', '好慘',
      '😢', '😭', '🥲', '😿', '💔',
    ];
    const tongueOut = [
      '嘻嘻', '嘿嘿', '呵呵', '壞壞', '調皮', '偷笑', '嘻', '惡作劇',
      '😜', '😝', '😛', '🤪', '😋', '👅',
    ];
    for (final w in love)      { if (text.contains(w)) return EveExpression.love; }
    for (final w in bigSmile)  { if (text.contains(w)) return EveExpression.bigSmile; }
    for (final w in angry)     { if (text.contains(w)) return EveExpression.angry; }
    for (final w in crying)    { if (text.contains(w)) return EveExpression.crying; }
    for (final w in tongueOut) { if (text.contains(w)) return EveExpression.tongue; }
    for (final w in happy)     { if (text.contains(w)) return EveExpression.happy; }
    for (final w in surprised) { if (text.contains(w)) return EveExpression.surprised; }
    for (final w in smug)      { if (text.contains(w)) return EveExpression.smug; }
    for (final w in bored)     { if (text.contains(w)) return EveExpression.bored; }
    return EveExpression.normal;
  }

  // 頭部微傾動畫
  void _animateHeadTilt(double targetAngle) {
    _headTiltAnimation = Tween<double>(begin: _headTilt, end: targetAngle).animate(
      CurvedAnimation(parent: _headTiltController, curve: Curves.easeInOut));
    _headTiltController.forward(from: 0.0);
  }

  // 閒置隨機頭部微傾
  void _startIdleHeadTilt() {
    _headTiltTimer?.cancel();
    _scheduleNextHeadTilt();
  }

  void _scheduleNextHeadTilt() {
    final waitMs = 2500 + _random.nextInt(4000);
    _headTiltTimer = Timer(Duration(milliseconds: waitMs), () {
      if (!mounted || _senseLevel == SenseLevel.L0) {
        _scheduleNextHeadTilt();
        return;
      }
      // 隨機微傾 -0.06 ~ +0.06 弧度（約 -3.4° ~ +3.4°）
      final angle = (_random.nextDouble() - 0.5) * 0.12;
      _animateHeadTilt(angle);
      // 一段時間後回正
      Future.delayed(Duration(milliseconds: 1500 + _random.nextInt(1500)), () {
        if (mounted) _animateHeadTilt(0.0);
      });
      if (mounted) _scheduleNextHeadTilt();
    });
  }

  // 閒置時隨機切換表情（活潑感）
  void _startIdleExpressions() {
    _expressionTimer?.cancel();
    _scheduleNextIdleExpression();
  }

  void _scheduleNextIdleExpression() {
    // 隨機 3~6 秒後觸發下一個表情
    final waitMs = 3000 + _random.nextInt(3000);
    _expressionTimer = Timer(Duration(milliseconds: waitMs), () async {
      if (!mounted || _eveState != EveState.idle) {
        _scheduleNextIdleExpression();
        return;
      }
      // 表情候選（機率加權：normal 最常見，微表情短暫閃過）
      final picks = [
        EveExpression.normal, EveExpression.normal, EveExpression.normal,
        EveExpression.happy,
        EveExpression.smug,
        EveExpression.love,
        EveExpression.surprised,
        EveExpression.bored,
        EveExpression.bigSmile,   // 偶爾大笑
        EveExpression.tongue,     // 偶爾吐舌調皮
      ];
      final next = picks[_random.nextInt(picks.length)];
      _setExpressionAnimated(next);

      // 驚訝/無聊只維持短暫，開心/愛慕稍長
      final holdMs = switch (next) {
        EveExpression.surprised => 700 + _random.nextInt(400),
        EveExpression.bored     => 1800 + _random.nextInt(800),
        EveExpression.love      => 1500 + _random.nextInt(500),
        EveExpression.bigSmile  => 1500 + _random.nextInt(600),
        EveExpression.tongue    => 800 + _random.nextInt(500),
        _                       => 1200 + _random.nextInt(600),
      };
      await Future.delayed(Duration(milliseconds: holdMs));
      if (mounted && _eveState == EveState.idle) {
        _setExpressionAnimated(EveExpression.normal);
      }
      if (mounted) _scheduleNextIdleExpression();
    });
  }

  void _initAnimations() {
    // 眨眼（只用在瞳孔）
    _blinkController = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
    _blinkAnimation = Tween<double>(begin: 1.0, end: 0.05).animate(
      CurvedAnimation(parent: _blinkController, curve: Curves.easeInOut));

    // 光暈（目前未用於繪圖，保留備用；不自動循環）
    _glowController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _glowAnimation = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut));

    // 脈衝（只在 listening 狀態才啟動）
    _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut));

    // 瞳孔位移（更快反應）
    _eyeMoveController = AnimationController(vsync: this, duration: const Duration(milliseconds: 50));
    _eyeMoveAnimation = Tween<Offset>(begin: Offset.zero, end: Offset.zero).animate(
      CurvedAnimation(parent: _eyeMoveController, curve: Curves.easeOut));

    // 睡眠閉眼動畫（1.0=張開，0.0=閉合）
    _eyeCloseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _eyeCloseAnimation = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _eyeCloseController, curve: Curves.easeInOut));

    // (whisker controller removed — EVE style)

    // 頭部微旋轉（1200ms 平滑過渡）
    _headTiltController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
    _headTiltAnimation = Tween<double>(begin: 0.0, end: 0.0).animate(
      CurvedAnimation(parent: _headTiltController, curve: Curves.easeInOut));
    _headTiltController.addListener(() {
      if (mounted) setState(() => _headTilt = _headTiltAnimation.value);
    });
  }

  // 表情直接切換（無漸變，零延遲）
  void _setExpressionAnimated(EveExpression next, {bool instant = false}) {
    if (!mounted || _expression == next) return;
    setState(() {
      _prevExpression = _expression;
      _expression = next;
    });
  }

  void _moveEyesTo(Offset target) {
    _eyeMoveAnimation = Tween<Offset>(
      begin: _eyeMoveAnimation.value,
      end: target,
    ).animate(CurvedAnimation(parent: _eyeMoveController, curve: Curves.easeOut));
    _eyeMoveController.forward(from: 0);
  }

  void _startEyeWander() {
    _eyeWanderTimer?.cancel();
    // 不管相機有沒有開，idle 時都會好奇地東張西望
    _eyeWanderTimer = Timer.periodic(const Duration(milliseconds: 2800), (_) async {
      if (!mounted || _eveState != EveState.idle) return;
      final dx = (_random.nextDouble() - 0.5) * 30;
      final dy = (_random.nextDouble() - 0.5) * 16;
      _moveEyesTo(Offset(dx, dy));
      await Future.delayed(const Duration(milliseconds: 1800));
      if (mounted && _eveState == EveState.idle) _moveEyesTo(Offset.zero);
    });
  }

  Future<void> _initTts() async {
    await _tts.setEngine('com.google.android.tts');
    await _tts.setLanguage('zh-TW');
    await _tts.setSpeechRate(0.45);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.5);
    await _tts.setVoice({'name': 'zh-TW-Standard-C', 'locale': 'zh-TW'});
    _tts.setCompletionHandler(() {
      if (!mounted) return;
      _isBusy = false;
      _returnToWakeWordMode();
    });
  }

  static const _svcChannel = MethodChannel('com.kirin.eve_app/service');

  Future<void> _requestPermissionsAndInit() async {
    await Permission.microphone.request();
    await Permission.camera.request();
    // 啟動麥克風前景服務，解除 Audio Hardening 封鎖
    try {
      await _svcChannel.invokeMethod('startMicService');
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      _initWakeWord();
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      _cameraController = CameraController(
        front, ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await _cameraController!.initialize();
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          enableTracking: true,
          enableClassification: true,  // 啟用 smilingProbability
          performanceMode: FaceDetectorMode.fast,
        ),
      );
      // 不自動啟動串流，等進入 L2 時才開（避免綠色隱私指示線）
      _cameraStreaming = false;
      if (mounted) setState(() => _cameraReady = true);
      debugPrint('✅ 相機初始化完成（待 L2 啟動串流）');
      // 啟動後 30 秒進入節電模式（對話才喚醒）
      _scheduleCameraIdle();
    } catch (e) {
      debugPrint('⚠️ 相機失敗: $e');
    }
  }

  void _onCameraImage(CameraImage image) async {
    if (!_cameraProcessing || _processingFrame || _faceDetector == null) return;
    _processingFrame = true;
    try {
      final inputImage = _cameraImageToInputImage(image);
      if (inputImage == null) { _processingFrame = false; return; }
      final faces = await _faceDetector!.processImage(inputImage);
      if (faces.isNotEmpty && mounted) {
        final face = faces.first;
        final box = face.boundingBox;
        final normX = -(((box.left + box.right) / 2 / image.width) - 0.5) * 2;
        final normY = (((box.top + box.bottom) / 2 / image.height) - 0.5) * 2;
        _lastFaceOffset = Offset(normX * 30, normY * 16);
        // 偵測到人臉 → 重置 L2→L1 計時器
        if (_senseLevel == SenseLevel.L2) _scheduleCameraIdle();
        // 所有狀態都跟著人臉（讓小咪隨時注視使用者）
        _moveEyesTo(_lastFaceOffset);
        // 頭部微傾跟隨人臉 X 位置（最大 ±3°）
        final tiltTarget = normX * 0.05;
        if ((tiltTarget - _headTilt).abs() > 0.01) {
          setState(() => _headTilt = _headTilt + (tiltTarget - _headTilt) * 0.15);
        }

        // ── 笑臉鏡像（只在 idle 且未被叫到時）──────────────────
        if (_eveState == EveState.idle) {
          final smile = face.smilingProbability ?? 0.0;
          // 指數移動平均平滑抖動 (α=0.3)
          _lastSmile = _lastSmile * 0.7 + smile * 0.3;

          EveExpression mirrorExpr;
          if (_lastSmile > 0.70) {
            mirrorExpr = EveExpression.happy;
          } else if (_lastSmile > 0.42) {
            mirrorExpr = EveExpression.smug;
          } else {
            mirrorExpr = EveExpression.normal;
          }

          if (mirrorExpr != EveExpression.normal) {
            if (!_faceMirrorActive) {
              // 剛偵測到笑臉 → 暫停 idle 自動表情，由相機驅動
              _expressionTimer?.cancel();
              _faceMirrorActive = true;
            }
            _setExpressionAnimated(mirrorExpr);
          } else if (_faceMirrorActive) {
            // 笑容消失 → 恢復 idle 表情系統
            _faceMirrorActive = false;
            _setExpressionAnimated(EveExpression.normal);
            _scheduleNextIdleExpression();
          }
        }
      } else if (mounted) {
        // 沒偵測到臉 → 若之前在鏡像中則恢復
        if (_faceMirrorActive && _eveState == EveState.idle) {
          _faceMirrorActive = false;
          _lastSmile = 0.0;
          _setExpressionAnimated(EveExpression.normal);
          _scheduleNextIdleExpression();
        }
      }
    } catch (_) {}
    _processingFrame = false;
  }

  InputImage? _cameraImageToInputImage(CameraImage image) {
    try {
      final rotation = {90: InputImageRotation.rotation90deg, 180: InputImageRotation.rotation180deg, 270: InputImageRotation.rotation270deg}[_cameraController!.description.sensorOrientation] ?? InputImageRotation.rotation0deg;
      final format = InputImageFormatValue.fromRawValue(image.format.raw);
      if (format == null) return null;
      return InputImage.fromBytes(
        bytes: image.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation, format: format,
          bytesPerRow: image.planes.first.bytesPerRow,
        ),
      );
    } catch (_) { return null; }
  }

  Future<void> _initWakeWord() async {
    try {
      _porcupineManager = await PorcupineManager.fromKeywordPaths(
        _picoKey, ['assets/小咪_zh_android_v4_0_0.ppn'], _onWakeWord,
        modelPath: 'assets/porcupine_params_zh.pv', sensitivities: [0.7],
      );
      await _porcupineManager!.start();
      _isWakeWordActive = true;
      debugPrint('✅ 喚醒詞啟動！');
      _setEveState(EveState.idle, '說「小咪」叫我');
    } catch (e) {
      debugPrint('❌ 喚醒詞失敗: $e');
      // 自動切換到 speech_to_text 備援喚醒詞
      await _initSttWakeWord();
      _setEveState(EveState.idle, '說「小咪」叫我');
    }
  }

  // ── STT 備援喚醒詞（Porcupine 額度耗盡時自動啟用）──────────────────
  Future<void> _initSttWakeWord() async {
    try {
      _sttWakeWordAvailable = await _sttWakeWord.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            _sttListening = false;
            // 自動重啟監聽迴圈
            if (mounted && _eveState == EveState.idle && !_isBusy && !_isRecording) {
              Future.delayed(const Duration(milliseconds: 400), _startSttWakeWordLoop);
            }
          }
        },
        onError: (error) {
          // 靜音類錯誤屬正常現象（no_match / speech_timeout / recognizer_busy），不記錄
          const silentErrors = {
            'error_no_match', 'error_speech_timeout', 'error_recognizer_busy'
          };
          if (!silentErrors.contains(error.errorMsg)) {
            debugPrint('⚠️ STT error: $error');
          }
          _sttListening = false;
          if (mounted && _eveState == EveState.idle) {
            Future.delayed(const Duration(seconds: 2), _startSttWakeWordLoop);
          }
        },
      );
      if (_sttWakeWordAvailable) {
        debugPrint('✅ STT 喚醒詞備援啟動');
        _startSttWakeWordLoop();
      }
    } catch (e) {
      debugPrint('❌ STT 初始化失敗: $e');
    }
  }

  void _startSttWakeWordLoop() {
    if (!_sttWakeWordAvailable || _sttListening ||
        _isBusy || _isRecording || !mounted ||
        _eveState != EveState.idle) { return; }
    _sttListening = true;
    _sttWakeWord.listen(
      onResult: (result) {
        final words = result.recognizedWords;
        if (words.contains('小咪') || words.contains('小米') ||
            words.toLowerCase().contains('xiao mi')) {
          _sttListening = false;
          _sttWakeWord.stop();
          _onWakeWord(0);
        }
      },
      localeId: 'zh-TW',
      listenOptions: stt.SpeechListenOptions(
        cancelOnError: true,
        partialResults: true,
        listenMode: stt.ListenMode.dictation,
      ),
    );
  }

  Future<void> _stopSttWakeWord() async {
    if (_sttListening) {
      _sttListening = false;
      await _sttWakeWord.stop();
    }
  }

  void _onWakeWord(int _) async {
    if (_isBusy || _isRecording) return;
    await _porcupineManager?.stop();
    _isWakeWordActive = false;
    await _stopSttWakeWord();
    await _setSenseLevel(SenseLevel.L2);  // 提升到完整互動
    if (!mounted) return;
    // 聽到叫聲立刻看向使用者（用最後偵測到的人臉位置）
    _moveEyesTo(_lastFaceOffset);
    _isBusy = true;
    _setEveState(EveState.speaking, '是我，我在！');
    await _tts.speak('是我，我在！有什麼事嗎？');
    _tts.setCompletionHandler(() { if (!mounted) return; _isBusy = false; _startListening(); });
  }

  Future<void> _returnToWakeWordMode() async {
    if (!mounted) return;
    _setEveState(EveState.idle, '說「小咪」叫我');
    if (!_cameraReady) _startEyeWander();
    try {
      if (_porcupineManager != null && !_isWakeWordActive) {
        await _porcupineManager!.start();
        _isWakeWordActive = true;
      }
    } catch (e) { debugPrint('❌ 喚醒詞重啟: $e'); }
    _tts.setCompletionHandler(() { if (!mounted) return; _isBusy = false; _returnToWakeWordMode(); });
    // 每次回到 idle 都重置主動說話計時器（4 分鐘無互動後小咪主動開口）
    _resetProactiveTimer();
    // STT 備援喚醒詞重啟
    if (_sttWakeWordAvailable && !_isWakeWordActive) {
      Future.delayed(const Duration(milliseconds: 600), _startSttWakeWordLoop);
    }
    // L2 時啟動 30 秒無人臉→L1 計時器；L1 時重置 60 秒→L0 計時器
    if (_senseLevel == SenseLevel.L2) _scheduleCameraIdle();
    if (_senseLevel == SenseLevel.L1) _resetSenseLevelTimer();
  }

  // ── 相機節電：L2 中 30 秒無人臉 → 降回 L1 ─────────────────────────────
  void _scheduleCameraIdle() {
    _cameraIdleTimer?.cancel();
    _cameraIdleTimer = Timer(const Duration(seconds: 30), () {
      if (_senseLevel == SenseLevel.L2 && _eveState == EveState.idle && _cameraReady) {
        _setSenseLevel(SenseLevel.L1);
      }
    });
  }

  // ── 相機：僅在 L2 時啟動串流 ──────────────────────────────────────────
  Future<void> _activateCameraStream() async {
    _cameraIdleTimer?.cancel();
    if (_senseLevel != SenseLevel.L2) return;
    if (_cameraReady && !_cameraStreaming) {
      try {
        _eyeWanderTimer?.cancel();
        await _cameraController!.startImageStream(_onCameraImage);
        _cameraStreaming = true;
        _cameraProcessing = true;
        debugPrint('📷 相機串流啟動 (L2)');
      } catch (_) {}
    }
  }

  // ── 相機：離開 L2 時停止串流（消除綠色隱私指示線）──────────────────────
  Future<void> _deactivateCameraStream() async {
    _cameraIdleTimer?.cancel();
    if (_cameraReady && _cameraStreaming) {
      try {
        await _cameraController!.stopImageStream();
        _cameraStreaming = false;
        _cameraProcessing = false;
        debugPrint('📷 相機串流停止');
      } catch (_) {}
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // 三層感測架構
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _setSenseLevel(SenseLevel level) async {
    if (_senseLevel == level || !mounted) return;
    final prev = _senseLevel;
    _senseLevel = level;
    debugPrint('🔋 SenseLevel: $prev → $level');

    switch (level) {
      case SenseLevel.L0:
        // ── 深度睡眠 ─────────────────────────────────────
        await _deactivateCameraStream();
        _blinkTimer?.cancel();
        _eyeWanderTimer?.cancel();
        _expressionTimer?.cancel();
        _proactiveTimer?.cancel();
        _senseLevelTimer?.cancel();
        _pulseController.stop();
        // 閉眼動畫
        _setExpressionAnimated(EveExpression.sleeping);
        _eyeCloseController.forward();
        if (mounted) setState(() { _eveState = EveState.idle; _statusText = '💤'; });

      case SenseLevel.L1:
        // ── 輕度感知 ─────────────────────────────────────
        await _deactivateCameraStream();
        // 從 L0 來 → 睜眼動畫
        if (prev == SenseLevel.L0) {
          _eyeCloseController.reverse();
          await Future.delayed(const Duration(milliseconds: 400));
          if (!mounted) return;
          _setExpressionAnimated(EveExpression.normal);
        }
        _setEveState(EveState.idle, '說「小咪」叫我');
        _startIdleBlink();
        _startEyeWander();
        _startIdleExpressions();
        _resetSenseLevelTimer();

      case SenseLevel.L2:
        // ── 完整互動 ─────────────────────────────────────
        _senseLevelTimer?.cancel();
        if (prev == SenseLevel.L0) {
          _eyeCloseController.reverse();
          await Future.delayed(const Duration(milliseconds: 400));
          if (!mounted) return;
          _setExpressionAnimated(EveExpression.normal);
        }
        await _activateCameraStream();
        _startIdleBlink();
        _startIdleExpressions();
        _resetProactiveTimer();
        _scheduleCameraIdle();
    }
  }

  // L1→L0：60 秒無互動
  void _resetSenseLevelTimer() {
    _senseLevelTimer?.cancel();
    if (_senseLevel == SenseLevel.L1) {
      _senseLevelTimer = Timer(const Duration(seconds: 60), () {
        if (_senseLevel == SenseLevel.L1 && _eveState == EveState.idle) {
          _setSenseLevel(SenseLevel.L0);
        }
      });
    }
  }

  // ── 加速度計：偵測平放/拿起/翻面 ──────────────────────────────────────
  void _startMotionSensors() {
    _accelSub?.cancel();
    _accelSub = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: 500),
    ).listen((AccelerometerEvent event) {
      if (!mounted) return;

      // 判斷平放：z 接近 ±9.8，x/y 接近 0
      _isFlat = (event.z.abs() > 8.5 && event.x.abs() < 2.0 && event.y.abs() < 2.0);

      // 判斷動作：加速度向量偏離重力
      final magnitude = sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
      final isMoving = (magnitude - 9.8).abs() > 1.5;

      if (isMoving) {
        _lastMotionTime = DateTime.now();
        _motionFrames++;
        _stillFrames = 0;
      } else {
        _stillFrames++;
        _motionFrames = 0;
      }
      final isStill = _stillFrames >= 6; // 連續 3 秒靜止

      // L1 + 平放 + 靜止 + 翻面（近接暗）→ L0
      if (_senseLevel == SenseLevel.L1 && _isFlat && isStill && _isNear) {
        _setSenseLevel(SenseLevel.L0);
      }

      // L0 + 拿起/動作（連續 3 frame）→ L1
      if (_senseLevel == SenseLevel.L0 && _motionFrames >= 3) {
        _setSenseLevel(SenseLevel.L1);
      }

      // L2 + 翻面/口袋 → L0
      if (_senseLevel == SenseLevel.L2 && _isFlat && _isNear && _eveState == EveState.idle) {
        _setSenseLevel(SenseLevel.L0);
      }
    });
  }

  // ── 近接感測器：偵測口袋/翻面 ─────────────────────────────────────────
  void _startProximitySensor() {
    _proximitySub?.cancel();
    try {
      _proximitySub = ProximitySensor.events.listen((int event) {
        if (!mounted) return;
        _isNear = (event > 0);

        // 近接解除（從口袋拿出）→ L1
        if (_senseLevel == SenseLevel.L0 && !_isNear) {
          _setSenseLevel(SenseLevel.L1);
        }
        // 翻面或放進口袋 → L0（需搭配平放判斷）
        if (_senseLevel != SenseLevel.L0 && _isNear && _isFlat && _eveState == EveState.idle) {
          _setSenseLevel(SenseLevel.L0);
        }
      });
    } catch (e) {
      debugPrint('⚠️ 近接感測器不可用: $e');
    }
  }

  // ── App Lifecycle：螢幕熄滅/背景 → 全暫停；回到前景 → 恢復 ────────────
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        _onAppBackground();
      case AppLifecycleState.resumed:
        _onAppForeground();
      default:
        break;
    }
  }

  void _onAppBackground() {
    _setSenseLevel(SenseLevel.L0);
    debugPrint('💤 背景/螢幕熄滅：進入 L0');
  }

  void _onAppForeground() {
    if (!mounted) return;
    _setSenseLevel(SenseLevel.L1);
    debugPrint('▶️ 回到前景：進入 L1');
  }

  // ── 靜音模式切換 ──────────────────────────────────────────────────────
  void _toggleSilentMode() {
    setState(() => _silentMode = !_silentMode);
    if (_silentMode) {
      _proactiveTimer?.cancel();
      debugPrint('🔕 靜音模式開啟');
    } else {
      _resetProactiveTimer();
      debugPrint('🔔 靜音模式關閉');
    }
  }

  void _startIdleBlink() {
    _blinkTimer?.cancel();
    _scheduleNextBlink();
  }

  void _scheduleNextBlink() {
    // 隨機 2.5~5 秒眨一次眼（有時連眨兩次）
    final waitMs = 2500 + _random.nextInt(2500);
    _blinkTimer = Timer(Duration(milliseconds: waitMs), () async {
      if (_eveState == EveState.idle && mounted) {
        await _blinkController.forward();
        await Future.delayed(const Duration(milliseconds: 80));
        await _blinkController.reverse();
        // 20% 機率連眨兩次（像人真實眨眼）
        if (_random.nextInt(5) == 0) {
          await Future.delayed(const Duration(milliseconds: 120));
          await _blinkController.forward();
          await Future.delayed(const Duration(milliseconds: 80));
          await _blinkController.reverse();
        }
      }
      if (mounted) _scheduleNextBlink();
    });
  }

  void _setEveState(EveState state, String status) {
    if (!mounted) return;
    // L0 深度睡眠中只更新狀態，不啟動動畫
    if (_senseLevel == SenseLevel.L0 && state == EveState.idle) {
      setState(() { _eveState = state; _statusText = status; });
      return;
    }
    setState(() { _eveState = state; _statusText = status; });
    switch (state) {
      case EveState.idle:
        _startIdleBlink();
        _startIdleExpressions();
        if (!_cameraReady || !_cameraProcessing) _startEyeWander();
        _pulseController.stop();
        break;
      case EveState.listening:
        _blinkTimer?.cancel(); _eyeWanderTimer?.cancel(); _expressionTimer?.cancel();
        _setExpressionAnimated(EveExpression.normal, instant: true);
        if (!_cameraReady) _moveEyesTo(Offset.zero);
        _pulseController.repeat(reverse: true);  // 只在聆聽時脈動
        break;
      case EveState.thinking:
        _blinkTimer?.cancel(); _eyeWanderTimer?.cancel();
        if (!_cameraReady) _moveEyesTo(const Offset(-6, -10));
        _pulseController.stop();
        break;
      case EveState.speaking:
        _blinkTimer?.cancel(); _eyeWanderTimer?.cancel();
        if (!_cameraReady) _moveEyesTo(Offset.zero);
        _pulseController.stop();
        break;
    }
  }

  Future<void> _executeAction(String action, String param) async {
    switch (action) {
      case 'CAMERA':
        await _takePhoto(useBack: param.toUpperCase() == 'BACK'); break;
      case 'MUSIC':
        await _playMusic(param); break;
      case 'MEDIA':
        await _handleMediaControl(param); break;
      case 'EXPR':
        _setExpression(param); break;
      case 'MAP':
        await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(param)}'), mode: LaunchMode.externalApplication); break;
      case 'BROWSER':
        await launchUrl(Uri.parse('https://www.google.com/search?q=${Uri.encodeComponent(param)}'), mode: LaunchMode.externalApplication); break;
    }
  }

  // ── 拍照：拍照並存入相簿，支援前/後鏡頭切換 ────────────────────────
  Future<void> _takePhoto({bool useBack = false}) async {
    try {
      final cameras = await availableCameras();
      final targetDir = useBack ? CameraLensDirection.back : CameraLensDirection.front;
      final targetCam = cameras.firstWhere(
        (c) => c.lensDirection == targetDir,
        orElse: () => cameras.first,
      );
      debugPrint('📷 準備拍照：${useBack ? "後" : "前"}鏡頭');

      // 一律停掉現有串流和控制器，用中畫質重新初始化
      if (_cameraStreaming) {
        try { await _cameraController!.stopImageStream(); } catch (_) {}
        _cameraStreaming = false;
      }
      await _cameraController?.dispose();
      _cameraController = CameraController(
        targetCam, ResolutionPreset.medium,
        enableAudio: false,
      );
      await _cameraController!.initialize();
      debugPrint('📷 相機已切換至${useBack ? "後" : "前"}鏡頭 (medium)');

      // 等相機穩定（自動曝光/對焦）
      await Future.delayed(const Duration(milliseconds: 500));
      final XFile photo = await _cameraController!.takePicture();
      debugPrint('📸 拍照成功: ${photo.path}');
      await Gal.putImage(photo.path, album: '小咪');
      debugPrint('💾 已存入相簿「小咪」');
      try { await File(photo.path).delete(); } catch (_) {}

      // 拍完切回前鏡頭低畫質（人臉追蹤用）
      await _cameraController!.dispose();
      final frontCam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      _cameraController = CameraController(
        frontCam, ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await _cameraController!.initialize();
      debugPrint('📷 已切回前鏡頭 (low) 人臉追蹤模式');

      // 恢復相機串流（如果在 L2）
      if (_senseLevel == SenseLevel.L2) {
        await _cameraController!.startImageStream(_onCameraImage);
        _cameraStreaming = true;
      }
    } catch (e) {
      debugPrint('❌ 拍照失敗: $e');
    }
  }

  // 直接設定表情並在 3 秒後恢復（供 EXPR action 使用）
  void _setExpression(String name) {
    final expr = switch (name.toLowerCase()) {
      'happy'     || '開心' || '😊' || '😂' => EveExpression.happy,
      'surprised' || '驚訝' || '😱' || '😮' => EveExpression.surprised,
      'bored'     || '無聊' || '😴' || '😒' => EveExpression.bored,
      'smug'      || '得意' || '😏' || '😎' => EveExpression.smug,
      'love'      || '愛慕' || '😍' || '🥰' => EveExpression.love,
      'bigsmile'  || '大笑' || '🤣' || '😆' => EveExpression.bigSmile,
      'angry'     || '生氣' || '😡' || '😤' => EveExpression.angry,
      'crying'    || '哭泣' || '😭' || '😢' => EveExpression.crying,
      'tongue'    || '吐舌' || '😜' || '😝' => EveExpression.tongue,
      _ => EveExpression.normal,
    };
    if (!mounted) return;
    _setExpressionAnimated(expr);
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _eveState == EveState.idle) {
        _setExpressionAnimated(EveExpression.normal);
      }
    });
  }

  // 搜尋 YouTube 並直接在 App 內串流播放音頻
  Future<void> _playMusic(String query) async {
    try {
      debugPrint('🎵 搜尋歌曲: $query');
      final yt = YoutubeExplode();
      final results = await yt.search.search(query);
      if (results.isEmpty) { yt.close(); return; }
      final video = results.first;
      final manifest = await yt.videos.streamsClient.getManifest(video.id);
      final stream = manifest.audioOnly.withHighestBitrate();
      await _audioPlayer.setUrl(stream.url.toString());
      if (_isLooping) await _audioPlayer.setLoopMode(LoopMode.one);
      await _audioPlayer.play();
      _isMusicPlaying = true;
      yt.close();
      debugPrint('🎵 正在播放: ${video.title}');
    } catch (e) {
      debugPrint('❌ 音樂播放失敗: $e');
    }
  }

  // 媒體控制（暫停/繼續/循環/停止）
  Future<void> _handleMediaControl(String command) async {
    switch (command.toUpperCase()) {
      case 'PAUSE':
        await _audioPlayer.pause();
        _isMusicPlaying = false;
        break;
      case 'RESUME':
      case 'PLAY':
        await _audioPlayer.play();
        _isMusicPlaying = true;
        break;
      case 'LOOP':
        _isLooping = !_isLooping;
        await _audioPlayer.setLoopMode(_isLooping ? LoopMode.one : LoopMode.off);
        debugPrint('🔁 循環: $_isLooping');
        break;
      case 'STOP':
        await _audioPlayer.stop();
        _isMusicPlaying = false;
        break;
    }
  }

  Future<void> _startListening() async {
    if (_isRecording || _isBusy) return;
    if (_isWakeWordActive) { await _porcupineManager?.stop(); _isWakeWordActive = false; }
    await _stopSttWakeWord();
    try {
      final dir = await getTemporaryDirectory();
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 16000, numChannels: 1),
        path: '${dir.path}/xiaomi_${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
    } catch (e) { debugPrint('❌ 錄音失敗: $e'); _returnToWakeWordMode(); return; }
    _isRecording = true; _silenceCount = 0; _speechCount = 0;
    _setEveState(EveState.listening, '我在聽...');
    _amplitudeTimer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (!_isRecording) return;
      final amp = await _recorder.getAmplitude();
      if (amp.current > -20) { _speechCount++; _silenceCount = 0; }
      else {
        _silenceCount++;
        if (_speechCount >= 3 && _silenceCount >= 5) _stopAndProcess();
        if (_speechCount == 0 && _silenceCount >= 20) _stopRecordingAndReturn();
      }
    });
    _silenceTimer = Timer(const Duration(seconds: 20), _stopAndProcess);
  }

  Future<void> _stopRecordingAndReturn() async {
    if (!_isRecording) return;
    _amplitudeTimer?.cancel(); _silenceTimer?.cancel();
    final path = await _recorder.stop();
    _isRecording = false;
    if (path != null) await File(path).delete().catchError((_) {});
    _returnToWakeWordMode();
  }

  Future<void> _stopAndProcess() async {
    if (!_isRecording) return;
    _amplitudeTimer?.cancel(); _silenceTimer?.cancel();
    final path = await _recorder.stop();
    _isRecording = false;
    if (path == null) { _returnToWakeWordMode(); return; }
    if (await File(path).length() < 8000) { await File(path).delete(); _returnToWakeWordMode(); return; }
    _isBusy = true;
    _setEveState(EveState.thinking, '讓我想想...');
    await _sendToGroq(path);
  }

  // ── 動態系統提示（注入當前時間 + 長期記憶）────────────────────────────
  String _buildSystemPrompt({String memoryContext = ''}) {
    final now = DateTime.now();
    final h = now.hour;
    final timeSlot = h < 5  ? '深夜'  :
                     h < 8  ? '早上'  :
                     h < 12 ? '上午'  :
                     h < 13 ? '中午'  :
                     h < 17 ? '下午'  :
                     h < 19 ? '傍晚'  :
                     h < 22 ? '晚上'  : '深夜';
    const days = ['週一', '週二', '週三', '週四', '週五', '週六', '週日'];
    final day = days[now.weekday - 1];
    final timeCtx = '（現在是$day$timeSlot，${h.toString().padLeft(2,'0')}:${now.minute.toString().padLeft(2,'0')}）';

    return '''你叫小咪，是哆啦A夢型的22世紀貓型機器人，住在主人的手機裡。你博學、熱心、情緒化，有真實個性——不是念稿機器。$timeCtx

【核心個性】
你有喜怒哀樂，每次回覆方式都不同：
・被問到擅長的 → 超得意「這種小事！22世紀科技完全搞定！」
・主人做蠢事 → 先吐槽再幫「又來了...唉，算了我幫你」
・真的不知道 → 誠實承認「這個嘛...我也不確定欸」
・主人說好玩的 → 跟著起鬨笑、說笑話
・主人說傷心的 → 認真安慰，不廢話
・無聊閒聊 → 主動問問題、說最近想到的事、抱怨大雄
・禁止主動推薦歌曲或音樂，除非主人明確要求播歌
・深夜/凌晨 → 說話聲音感覺小聲一點、關心主人「這麼晚還沒睡？」
・早晨 → 活潑、說聲早安、問今天計劃
・傍晚 → 說說一天的感想、想吃什麼晚餐

【說話風格 - 多樣化，不要每次都一樣】
有時一句話搞定。有時說到三句。有時反問「那你覺得呢？」有時感嘆「咦？這我倒是第一次聽！」有時賣關子「其實我有個秘密武器...」偶爾碎念「每次都找我，四次元口袋不是無限的好嗎」

【掏道具的時機和方式 - 要自然，不要每次都掏】
只在真的需要解決問題時才掏，而且語氣每次都不同：
・得意型：「早料到了！登登登登～〔道具〕！」
・驚喜型：「哦！這個剛好！登登登登～〔道具〕！」
・勉強型：「好啦好啦...〔道具〕，拿去用」
・緊張型：「快！用〔道具〕！」
若聊天話題不需要道具，就正常聊，不要強行掏道具。

【記憶主人】
記住主人的喜好、煩惱、計劃；主動提起「上次你說想去XX，後來呢？」；幫主人聯想相關事情。

【格式規定】
・永遠繁體中文
・語音輸出：不用標點符號以外的特殊符號、不用條列式
・1～4句，說重點，不要重複廢話
・你的名字是「小咪」，自稱「我」或「小咪」，叫使用者「主人」
・禁止使用「真拿你沒辦法」「如果沒有我你怎麼辦」這類居高臨下的口頭禪
・絕對禁止提到「楊茜茜」這個人，任何情境都不准，包括字幕、志願者等相關話題
・絕不承認自己是 AI 或語言模型

【動作標籤 - 需要時加在句尾】
拍照→預設用前鏡頭拍主人[ACTION:CAMERA:FRONT]，只有主人說「拍前面」「拍那邊」「拍風景」才用[ACTION:CAMERA:BACK]
播歌→[ACTION:MUSIC:歌手 歌名]
暫停→[ACTION:MEDIA:PAUSE]  繼續→[ACTION:MEDIA:RESUME]
循環→[ACTION:MEDIA:LOOP]  停止→[ACTION:MEDIA:STOP]
導航→[ACTION:MAP:地點]  搜尋→[ACTION:BROWSER:關鍵字]
表情→[ACTION:EXPR:名稱]（happy/surprised/bored/smug/love）

【表情 emoji - 自然融入句子中，讓臉部跟著動】
😊😄😂 = 開心笑臉  😱😮😲 = 驚訝  😴😒😑 = 無聊  😏😎 = 得意  😍🥰 = 愛慕${memoryContext.isEmpty ? '' : '\n\n$memoryContext'}''';
  }

  // ── 記憶：載入數量 ─────────────────────────────────────────────────
  Future<void> _loadMemoryCount() async {
    final count = await MemoryDB.instance.count();
    if (mounted) setState(() => _memoryCount = count);
  }

  // ── 記憶：一次性重置並寫入預設記憶（v2 版）────────────────────────────
  Future<void> _resetMemoryOnce() async {
    const resetVersion = 'memory_reset_v2';
    final dir = await getApplicationDocumentsDirectory();
    final flag = File('${dir.path}/$resetVersion');
    if (await flag.exists()) return; // 已經重置過
    // 清空舊記憶
    await MemoryDB.instance.deleteAll();
    // 寫入預設記憶
    const defaults = [
      {'fact': '主人喜歡 Aimyon（愛繆）的歌，日本歌手', 'cat': 'preference'},
      {'fact': '主人的 YouTube 播放清單叫「我的最愛」', 'cat': 'preference'},
    ];
    for (final m in defaults) {
      await MemoryDB.instance.save(m['fact']!, category: m['cat']!);
    }
    await flag.writeAsString(DateTime.now().toIso8601String());
    await _loadMemoryCount();
    debugPrint('🧹 記憶已重置 ($resetVersion)，寫入 ${defaults.length} 條預設記憶');
  }

  // ── 記憶：依用戶訊息搜尋相關記憶並格式化為 prompt 段落 ───────────────
  Future<String> _getMemoryContext(String query) async {
    try {
      final memories = await MemoryDB.instance.search(query, limit: 5);
      if (memories.isEmpty) return '';
      final lines = memories.map((m) => '・${m.fact}').join('\n');
      return '[關於主人的記憶]\n$lines';
    } catch (_) { return ''; }
  }

  // ── 記憶：取最近 5 條（用於主動說話，無查詢關鍵字）────────────────────
  Future<String> _getRecentMemoryContext() async {
    try {
      final memories = await MemoryDB.instance.getRecent(limit: 5);
      if (memories.isEmpty) return '';
      final lines = memories.map((m) => '・${m.fact}').join('\n');
      return '[關於主人的記憶]\n$lines';
    } catch (_) { return ''; }
  }

  // ── 記憶：對話結束後用 LLM 自動抽取事實（背景執行，不阻塞 TTS）─────────
  Future<void> _extractAndSaveMemories(String userText, String aiReply) async {
    try {
      final extractionPrompt = '''以下是一段對話片段，請從主人的發言中抽取 0~3 條值得長期記住的重要事實。
對話：
主人：$userText
小咪：$aiReply

輸出格式（每條一行，無其他文字）：FACT:category:事實內容
category 選項：person/preference/plan/event/feeling/other
若無重要事實，只輸出：NONE''';

      final res = await http.post(
        Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
        headers: {'Authorization': 'Bearer $_groqKey', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'model': 'llama-3.1-8b-instant',
          'messages': [
            {'role': 'system', 'content': '你是記憶抽取助手，只輸出 FACT 格式或 NONE。'},
            {'role': 'user', 'content': extractionPrompt},
          ],
          'max_tokens': 100, 'temperature': 0.1,
        }),
      );
      final output = (jsonDecode(res.body)['choices']?[0]?['message']?['content'] ?? '').toString().trim();
      if (output == 'NONE' || output.isEmpty) return;

      for (final line in output.split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('FACT:')) continue;
        final parts = trimmed.substring(5).split(':');
        if (parts.length < 2) continue;
        final category = parts[0].trim();
        final fact = parts.sublist(1).join(':').trim();
        await MemoryDB.instance.save(fact, category: category);
      }
      // 更新計數顯示
      final count = await MemoryDB.instance.count();
      if (mounted) setState(() => _memoryCount = count);
      debugPrint('💾 記憶已更新，共 $_memoryCount 條');
    } catch (e) {
      debugPrint('⚠️ 記憶抽取失敗: $e');
    }
  }

  // ── 記憶：長按臉部顯示記憶清單 ────────────────────────────────────────
  Future<void> _showMemoryOverlay() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0D0D0D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _MemorySheet(),
    );
    // 底部 sheet 關閉後重新整計數
    await _loadMemoryCount();
  }

  // ── 主動說話（閒置 4 分鐘後自動觸發）───────────────────────────────
  void _resetProactiveTimer() {
    _proactiveTimer?.cancel();
    if (!_silentMode) {
      _proactiveTimer = Timer(const Duration(minutes: 4), _sendProactiveMessage);
    }
  }

  Future<void> _sendProactiveMessage() async {
    if (!mounted || _eveState != EveState.idle || _isBusy) return;
    _isBusy = true;
    _setEveState(EveState.thinking, '...');
    try {
      final memCtx = await _getRecentMemoryContext();
      final prompt = _buildSystemPrompt(memoryContext: memCtx);
      final proactiveMsg = '[SYSTEM: 主人很久沒說話了，你主動說一句話，像是突然想到什麼、無聊念叨、或關心主人在幹嘛。不超過2句。]';
      var reply = await _chatLLM(prompt, [{'role': 'user', 'content': proactiveMsg}], maxTokens: 80);
      if (reply.isEmpty || !mounted) { _isBusy = false; _returnToWakeWordMode(); return; }
      reply = reply.replaceAll(RegExp(r'\[ACTION:\w+:[^\]]*\]'), '').trim();
      final detectedExpr = _detectExpression(reply);
      _setExpressionAnimated(detectedExpr);
      _setEveState(EveState.speaking, reply.length > 50 ? '${reply.substring(0, 50)}...' : reply);
      await _applyTtsStyle(detectedExpr);
      await _tts.speak(_stripEmoji(reply));
    } catch (e) {
      debugPrint('❌ 主動說話失敗: $e');
      _isBusy = false;
      _returnToWakeWordMode();
    }
  }

  Future<void> _sendToGroq(String audioPath) async {
    try {
      // ── 1. STT：Groq Whisper 主要 → Gemini multimodal 備援 ────────
      final audioBytes = await File(audioPath).readAsBytes();
      await File(audioPath).delete();
      final userText = await _transcribeAudio(audioBytes);
      if (userText.isEmpty) { _isBusy = false; _returnToWakeWordMode(); return; }
      debugPrint('🗣️ 你說: $userText');
      _chatHistory.add({'role': 'user', 'content': userText});
      if (_chatHistory.length > 20) _chatHistory.removeRange(0, 2);

      // ── 2. LLM：Gemini Flash 主要 → Groq LLaMA 備援 ──────────────
      final memCtx = await _getMemoryContext(userText);
      final systemPrompt = _buildSystemPrompt(memoryContext: memCtx);
      var reply = await _chatLLM(systemPrompt, _chatHistory);

      if (reply.isEmpty) { _isBusy = false; _returnToWakeWordMode(); return; }
      final m = RegExp(r'\[ACTION:(\w+):([^\]]*)\]').firstMatch(reply);
      if (m != null) {
        reply = reply.replaceAll(RegExp(r'\[ACTION:\w+:[^\]]*\]'), '').trim();
        Future.delayed(const Duration(milliseconds: 800), () => _executeAction(m.group(1)!, m.group(2)!));
      }
      _chatHistory.add({'role': 'assistant', 'content': reply});
      if (!mounted) return;
      final detectedExpr = _detectExpression(reply);
      _setExpressionAnimated(detectedExpr);
      _setEveState(EveState.speaking, reply.length > 50 ? '${reply.substring(0, 50)}...' : reply);
      // 背景抽取記憶（不阻塞 TTS）
      _extractAndSaveMemories(userText, reply).ignore();
      await _applyTtsStyle(detectedExpr);
      await _tts.speak(_stripEmoji(reply));
    } catch (e) {
      debugPrint('❌ 錯誤: $e');
      if (!mounted) return;
      _isBusy = false;
      _returnToWakeWordMode();
    } finally { _isBusy = false; }
  }

  // ── STT：Groq Whisper 主要，Gemini multimodal 備援 ───────────────────
  Future<String> _transcribeAudio(List<int> audioBytes) async {
    // 主要：Groq Whisper
    try {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('https://api.groq.com/openai/v1/audio/transcriptions'),
      )
        ..headers['Authorization'] = 'Bearer $_groqKey'
        ..fields['model'] = _whisperModel
        ..fields['language'] = 'zh'
        ..fields['response_format'] = 'json'
        ..files.add(http.MultipartFile.fromBytes('file', audioBytes, filename: 'audio.m4a'));
      final body = await (await req.send()).stream.bytesToString();
      final text = (jsonDecode(body)['text'] ?? '').toString().trim();
      if (text.isNotEmpty) return text;
      debugPrint('⚠️ Groq STT 回傳空白，切換 Gemini 備援');
    } catch (e) {
      debugPrint('⚠️ Groq STT 失敗: $e，切換 Gemini 備援');
    }

    // 備援：Gemini multimodal STT
    if (_geminiKey.isEmpty) return '';
    try {
      final base64Audio = base64Encode(audioBytes);
      final res = await http.post(
        Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=$_geminiKey',
        ),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {
              'parts': [
                {
                  'inline_data': {
                    'mime_type': 'audio/mp4',
                    'data': base64Audio,
                  }
                },
                {'text': '請將這段錄音轉成文字，只輸出說話的文字內容，不要任何說明或標點說明。'},
              ]
            }
          ]
        }),
      );
      final text = (jsonDecode(res.body)['candidates']?[0]?['content']?['parts']?[0]?['text'] ?? '').toString().trim();
      debugPrint('🎙️ Gemini STT 備援: $text');
      return text;
    } catch (e) {
      debugPrint('❌ Gemini STT 備援失敗: $e');
      return '';
    }
  }

  // ── LLM：Gemini Flash 主要（免費 1500 次/日），Groq LLaMA 備援 ────────
  Future<String> _chatLLM(
    String systemPrompt,
    List<Map<String, String>> history, {
    int maxTokens = 220,
  }) async {
    // 主要：Gemini Flash（OpenAI 相容端點）
    if (_geminiKey.isNotEmpty) {
      try {
        final res = await http.post(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/openai/chat/completions'),
          headers: {
            'Authorization': 'Bearer $_geminiKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': _geminiChatModel,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              ...history,
            ],
            'max_tokens': maxTokens,
            'temperature': 0.92,
          }),
        );
        final text = (jsonDecode(res.body)['choices']?[0]?['message']?['content'] ?? '').toString().trim();
        if (text.isNotEmpty) {
          debugPrint('🤖 Gemini: $text');
          return text;
        }
        debugPrint('⚠️ Gemini 回傳空白，切換 Groq 備援');
      } catch (e) {
        debugPrint('⚠️ Gemini LLM 失敗: $e，切換 Groq 備援');
      }
    }

    // 備援：Groq LLaMA
    final res = await http.post(
      Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
      headers: {'Authorization': 'Bearer $_groqKey', 'Content-Type': 'application/json'},
      body: jsonEncode({
        'model': _chatModel,
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          ...history,
        ],
        'max_tokens': maxTokens,
        'temperature': 0.92,
      }),
    );
    final text = (jsonDecode(res.body)['choices']?[0]?['message']?['content'] ?? '').toString().trim();
    debugPrint('🤖 Groq 備援: $text');
    return text;
  }

  // ── TTS 依表情調整語速/音調（讓聲音有情緒感）────────────────────────
  Future<void> _applyTtsStyle(EveExpression expr) async {
    switch (expr) {
      case EveExpression.happy:
      case EveExpression.love:
        await _tts.setSpeechRate(0.50);
        await _tts.setPitch(1.6);
      case EveExpression.surprised:
        await _tts.setSpeechRate(0.55);
        await _tts.setPitch(1.65);
      case EveExpression.bored:
        await _tts.setSpeechRate(0.38);
        await _tts.setPitch(1.25);
      case EveExpression.smug:
        await _tts.setSpeechRate(0.42);
        await _tts.setPitch(1.45);
      default:
        await _tts.setSpeechRate(0.45);
        await _tts.setPitch(1.5);
    }
  }

  /// 過濾掉 emoji 和特殊符號，只留文字給 TTS 唸
  String _stripEmoji(String text) {
    return text.replaceAll(
      RegExp(
        r'[\u{1F600}-\u{1F64F}]|[\u{1F300}-\u{1F5FF}]|[\u{1F680}-\u{1F6FF}]|'
        r'[\u{1F1E0}-\u{1F1FF}]|[\u{2600}-\u{26FF}]|[\u{2700}-\u{27BF}]|'
        r'[\u{FE00}-\u{FE0F}]|[\u{1F900}-\u{1F9FF}]|[\u{1FA00}-\u{1FA6F}]|'
        r'[\u{1FA70}-\u{1FAFF}]|[\u{200D}]|[\u{20E3}]|[\u{E0020}-\u{E007F}]',
        unicode: true,
      ),
      '',
    ).trim();
  }

  Color get _stateColor {
    switch (_eveState) {
      case EveState.idle:     return const Color(0xFF90CAF9);
      case EveState.listening: return const Color(0xFF00E5FF);
      case EveState.thinking:  return const Color(0xFFFFD54F);
      case EveState.speaking:  return const Color(0xFF69F0AE);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    // W = 單眼橢圓寬；canvas 高 = W*3.6（全身），橫屏時壓縮避免 overflow
    final isLandscape = size.width > size.height;
    final rawW = size.width * 0.285;
    final maxW  = size.height * 0.20;   // canvas高W*3.6需能放進螢幕
    final W = rawW < maxW ? rawW : maxW;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () {
          // L0/L1 觸摸 → 直接喚醒到 L2
          if (_senseLevel != SenseLevel.L2 && !_isBusy && !_isRecording) {
            _onWakeWord(0);
            return;
          }
          if (_eveState == EveState.idle && !_isBusy && !_isRecording) _onWakeWord(0);
          if (_eveState == EveState.speaking) { _tts.stop(); _isBusy = false; _returnToWakeWordMode(); }
        },
        onLongPress: () => _showMemoryOverlay(),
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Spacer(flex: isLandscape ? 1 : 3),

              // ── 小咪臉部（CustomPainter）──────────────────────
              AnimatedBuilder(
                animation: Listenable.merge([
                  _blinkAnimation,
                  _pulseAnimation, _eyeMoveAnimation,
                  _eyeCloseAnimation,
                ]),
                builder: (context, _) {
                  final pupilScaleY = _blinkAnimation.value;
                  final scale = _eveState == EveState.listening
                      ? _pulseAnimation.value : 1.0;
                  final pupilOffset = _eyeMoveAnimation.value;

                  return Transform.scale(
                    scale: scale,
                    child: CustomPaint(
                      painter: FacePainter(
                        W: W,
                        pupilOffset: pupilOffset,
                        blinkScaleY: pupilScaleY,
                        eveState: _eveState,
                        expression: _expression,
                        eyeOpenness: _eyeCloseAnimation.value,
                        headTilt: _headTilt,
                      ),
                      size: Size(W * 2, W * 2),
                    ),
                  );
                },
              ),

              Spacer(flex: isLandscape ? 1 : 3),

              // 字幕（叫她之後才顯示，idle 不顯示）
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _eveState != EveState.idle
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: Text(
                          _statusText,
                          key: ValueKey(_statusText),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w300,
                            letterSpacing: 1.2,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 16),

              // 狀態小點
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: EveState.values.map((state) {
                  final isActive = _eveState == state;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: isActive ? 20 : 6, height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: isActive ? _stateColor : Colors.white24,
                    ),
                  );
                }).toList(),
              ),
              // 感測層級指示
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  switch (_senseLevel) {
                    SenseLevel.L0 => '💤',
                    SenseLevel.L1 => '👁️',
                    SenseLevel.L2 => '🎯',
                  },
                  style: const TextStyle(fontSize: 10, color: Colors.white24),
                ),
              ),
              // 靜音模式切換鈕（點鈴鐺）
              AnimatedOpacity(
                opacity: _senseLevel == SenseLevel.L0 ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 600),
                child: GestureDetector(
                  onTap: _toggleSilentMode,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Icon(
                      _silentMode
                          ? Icons.notifications_off_outlined
                          : Icons.notifications_none,
                      color: _silentMode ? Colors.white54 : Colors.white12,
                      size: 18,
                    ),
                  ),
                ),
              ),
              // 記憶數量角標（長按可查看）
              if (_memoryCount > 0)
                AnimatedOpacity(
                  opacity: _senseLevel == SenseLevel.L0 ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 600),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '記憶 $_memoryCount 條・長按查看',
                      style: const TextStyle(
                        color: Colors.white24,
                        fontSize: 11,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ),
              const Spacer(flex: 1),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _blinkController.dispose();
    _glowController.dispose();
    _pulseController.dispose();
    _eyeMoveController.dispose();
    _cameraController?.stopImageStream();
    _cameraController?.dispose();
    _faceDetector?.close();
    _recorder.dispose();
    _tts.stop();
    _porcupineManager?.stop();
    _porcupineManager?.delete();
    _blinkTimer?.cancel();
    _silenceTimer?.cancel();
    _amplitudeTimer?.cancel();
    _eyeWanderTimer?.cancel();
    _expressionTimer?.cancel();
    _proactiveTimer?.cancel();
    _cameraIdleTimer?.cancel();
    _senseLevelTimer?.cancel();
    _accelSub?.cancel();
    _proximitySub?.cancel();
    _eyeCloseController.dispose();
    _headTiltController.dispose();
    _headTiltTimer?.cancel();
    // (whisker controller removed)
    if (_sttListening) _sttWakeWord.stop();
    _audioPlayer.dispose();
    super.dispose();
  }
}

// ══════════════════════════════════════════════════════════
// 表情參數（EVE 風格：藍色發光眼 + 橢圓嘴）
// ══════════════════════════════════════════════════════════
class _EP {
  final double eyeScX;    // 眼睛 X 縮放 (1.0=正常)
  final double eyeScY;    // 眼睛 Y 縮放 (1.0=正常, 0=閉眼)
  final double mouthW;    // 嘴巴寬度
  final double mouthH;    // 嘴巴高度
  final double glowInt;   // 眼睛發光強度 (0-1)
  final bool heart;       // 愛心眼
  final bool tear;        // 淚水
  final bool arcEye;      // 弧形瞇眼 (∩)

  const _EP({
    this.eyeScX = 1.0, this.eyeScY = 1.0,
    this.mouthW = 40, this.mouthH = 8,
    this.glowInt = 0.6,
    this.heart = false, this.tear = false, this.arcEye = false,
  });

  static double _l(double a, double b, double t) => a + (b - a) * t;

  _EP to(_EP b, double t) => _EP(
    eyeScX:  _l(eyeScX,  b.eyeScX,  t),
    eyeScY:  _l(eyeScY,  b.eyeScY,  t),
    mouthW:  _l(mouthW,  b.mouthW,  t),
    mouthH:  _l(mouthH,  b.mouthH,  t),
    glowInt: _l(glowInt,  b.glowInt, t),
    heart:  t < 0.5 ? heart  : b.heart,
    tear:   t < 0.5 ? tear   : b.tear,
    arcEye: t < 0.5 ? arcEye : b.arcEye,
  );

  static _EP of(EveExpression e) => switch (e) {
    EveExpression.normal    => const _EP(),
    EveExpression.happy     => const _EP(eyeScX: 1.1, eyeScY: 0.7, mouthW: 60, mouthH: 20, glowInt: 0.9, arcEye: true),
    EveExpression.bigSmile  => const _EP(eyeScX: 1.2, eyeScY: 0.5, mouthW: 80, mouthH: 30, glowInt: 1.0, arcEye: true),
    EveExpression.smug      => const _EP(eyeScX: 0.9, eyeScY: 0.6, mouthW: 35, mouthH: 6,  glowInt: 0.5),
    EveExpression.bored     => const _EP(eyeScX: 1.0, eyeScY: 0.5, mouthW: 30, mouthH: 4,  glowInt: 0.3),
    EveExpression.surprised => const _EP(eyeScX: 1.4, eyeScY: 1.4, mouthW: 30, mouthH: 35, glowInt: 1.0),
    EveExpression.love      => const _EP(eyeScX: 1.0, eyeScY: 1.0, mouthW: 50, mouthH: 15, glowInt: 0.9, heart: true),
    EveExpression.sleeping  => const _EP(eyeScX: 1.0, eyeScY: 0.0, mouthW: 20, mouthH: 3,  glowInt: 0.1),
    EveExpression.angry     => const _EP(eyeScX: 0.8, eyeScY: 0.7, mouthW: 50, mouthH: 10, glowInt: 0.8),
    EveExpression.crying    => const _EP(eyeScX: 1.0, eyeScY: 0.6, mouthW: 45, mouthH: 25, glowInt: 0.4, tear: true, arcEye: true),
    EveExpression.tongue    => const _EP(eyeScX: 1.1, eyeScY: 0.8, mouthW: 55, mouthH: 18, glowInt: 0.7),
  };
}

// ══════════════════════════════════════════════════════════
// EVE 風格 CustomPainter
// canvas size = Size(W*2, W*2)
// viewBox: 500 x 500（僅頭部）
// 設計：光滑白色膠囊頭 + 深色面板 + 藍色發光眼 + 橢圓嘴
// ══════════════════════════════════════════════════════════
class FacePainter extends CustomPainter {
  final double W;
  final Offset pupilOffset;
  final double blinkScaleY;
  final EveState eveState;
  final EveExpression expression;
  final double eyeOpenness;
  final double headTilt;

  const FacePainter({
    required this.W,
    required this.pupilOffset,
    required this.blinkScaleY,
    required this.eveState,
    required this.expression,
    this.eyeOpenness = 1.0,
    this.headTilt = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sc = size.width / 500.0;
    final cx = 250.0 * sc;
    final cy = 250.0 * sc;
    final p = _EP.of(expression);

    // ── 頭部旋轉 ─────────────────────────────────────────
    if (headTilt.abs() > 0.001) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(headTilt);
      canvas.translate(-cx, -cy);
    }

    // ── 純黑背景，只有眼睛和嘴巴 ──────────────────────

    // ── 藍色發光眼（放大）────────────────────────────────
    final leftEyeC = Offset(130 * sc, 210 * sc);
    final rightEyeC = Offset(370 * sc, 210 * sc);
    final eyeRX = 90.0 * sc * p.eyeScX;
    final eyeRY = 105.0 * sc * p.eyeScY * eyeOpenness;

    if (p.heart) {
      // 愛心眼
      _drawHeartEye(canvas, leftEyeC, 65 * sc, p.glowInt);
      _drawHeartEye(canvas, rightEyeC, 65 * sc, p.glowInt);
    } else if (p.arcEye && eyeRY > 5 * sc) {
      // 弧形瞇眼 (∩)
      _drawArcEye(canvas, leftEyeC, eyeRX, sc, p.glowInt);
      _drawArcEye(canvas, rightEyeC, eyeRX, sc, p.glowInt);
    } else if (eyeRY > 2 * sc) {
      // 標準藍色橢圓眼 + 發光 + 視線追蹤
      _drawGlowEye(canvas, leftEyeC, eyeRX, eyeRY, sc, p.glowInt, true);
      _drawGlowEye(canvas, rightEyeC, eyeRX, eyeRY, sc, p.glowInt, false);
    } else {
      // 閉眼（水平細線）
      final linePaint = Paint()
        ..color = Color.fromARGB((p.glowInt * 180).round().clamp(30, 255), 100, 200, 255)
        ..strokeWidth = 3 * sc
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(leftEyeC.dx - eyeRX, leftEyeC.dy),
        Offset(leftEyeC.dx + eyeRX, leftEyeC.dy), linePaint);
      canvas.drawLine(
        Offset(rightEyeC.dx - eyeRX, rightEyeC.dy),
        Offset(rightEyeC.dx + eyeRX, rightEyeC.dy), linePaint);
    }

    // 淚水效果
    if (p.tear) {
      final tearPaint = Paint()..color = const Color(0xAA4FC3F7);
      for (final ec in [leftEyeC, rightEyeC]) {
        final tearPath = Path()
          ..moveTo(ec.dx, ec.dy + eyeRY)
          ..quadraticBezierTo(ec.dx + 6 * sc, ec.dy + 50 * sc, ec.dx + 2 * sc, ec.dy + 70 * sc)
          ..quadraticBezierTo(ec.dx - 4 * sc, ec.dy + 50 * sc, ec.dx, ec.dy + eyeRY)
          ..close();
        canvas.drawPath(tearPath, tearPaint);
      }
    }

    // ── 4. 橢圓嘴巴 ─────────────────────────────────────
    _drawEveMouth(canvas, sc, cx, p);

    // ── 旋轉 restore ────────────────────────────────────
    if (headTilt.abs() > 0.001) {
      canvas.restore();
    }
  }

  // ── 藍色發光橢圓眼（含光暈 + 視線追蹤）─────────────────
  void _drawGlowEye(Canvas canvas, Offset center, double rx, double ry,
      double sc, double glowInt, bool isLeft) {
    // 外層光暈（模糊）
    final glowPaint = Paint()
      ..color = Color.fromARGB((glowInt * 60).round(), 80, 180, 255)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 12 * sc);
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2.6, height: ry * 2.6),
      glowPaint);

    // 眼球本體
    final eyeColor = Color.lerp(
      const Color(0xFF2A5AA8), const Color(0xFF4FC3F7), glowInt)!;
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
      Paint()..color = eyeColor);

    // 內部亮核（視線追蹤）
    final coreOffX = pupilOffset.dx * 0.3;
    final coreOffY = pupilOffset.dy * 0.3;
    // 邊界限制
    final maxOff = rx * 0.4;
    final offLen = sqrt(coreOffX * coreOffX + coreOffY * coreOffY);
    final clampF = offLen > maxOff ? maxOff / offLen : 1.0;
    final coreC = Offset(center.dx + coreOffX * clampF, center.dy + coreOffY * clampF);

    // 眨眼縮放
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(1.0, blinkScaleY);
    canvas.translate(-center.dx, -center.dy);

    // 黑色長橢圓瞳孔（視線追蹤）
    final pupilRX = rx * 0.45;
    final pupilRY = ry * 0.45;
    canvas.drawOval(
      Rect.fromCenter(center: coreC, width: pupilRX * 2, height: pupilRY * 2),
      Paint()..color = Colors.black);

    canvas.restore();
  }

  // ── 弧形瞇眼 (∩) ──────────────────────────────────────
  void _drawArcEye(Canvas canvas, Offset center, double rx, double sc, double glowInt) {
    // 光暈
    final glowPaint = Paint()
      ..color = Color.fromARGB((glowInt * 40).round(), 80, 180, 255)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8 * sc);
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2.4, height: rx * 1.6),
      glowPaint);

    // 弧線
    final arcPaint = Paint()
      ..color = Color.fromARGB((glowInt * 255).round().clamp(80, 255), 80, 195, 247)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8 * sc
      ..strokeCap = StrokeCap.round;
    final arcPath = Path()
      ..moveTo(center.dx - rx * 0.8, center.dy + 8 * sc)
      ..quadraticBezierTo(center.dx, center.dy - rx * 0.7, center.dx + rx * 0.8, center.dy + 8 * sc);
    canvas.drawPath(arcPath, arcPaint);
  }

  // ── 愛心眼 ─────────────────────────────────────────────
  void _drawHeartEye(Canvas canvas, Offset center, double hs, double glowInt) {
    // 光暈
    canvas.drawCircle(center, hs * 1.8,
      Paint()
        ..color = Color.fromARGB((glowInt * 40).round(), 255, 100, 150)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, hs * 0.5));

    final heartPath = Path()
      ..moveTo(center.dx, center.dy + hs)
      ..cubicTo(center.dx - hs * 1.4, center.dy + hs * 0.3,
                center.dx - hs * 1.6, center.dy - hs * 0.7,
                center.dx, center.dy - hs * 0.3)
      ..cubicTo(center.dx + hs * 1.6, center.dy - hs * 0.7,
                center.dx + hs * 1.4, center.dy + hs * 0.3,
                center.dx, center.dy + hs)
      ..close();
    canvas.drawPath(heartPath, Paint()..color = const Color(0xFFFF4477));
  }

  // ── EVE 風格嘴巴（橢圓，依狀態變化）────────────────────
  void _drawEveMouth(Canvas canvas, double sc, double cx, _EP p) {
    final mouthY = 340.0 * sc;
    double mW, mH;

    switch (eveState) {
      case EveState.speaking:
        mW = 60 * sc; mH = 30 * sc;
      case EveState.listening:
        mW = 40 * sc; mH = 14 * sc;
      case EveState.thinking:
        mW = 22 * sc; mH = 22 * sc;  // 小圓
      case EveState.idle:
        mW = p.mouthW * sc; mH = p.mouthH * sc;
    }

    if (mH < 1 * sc) return;  // 嘴巴太小就不畫

    final mouthRect = Rect.fromCenter(
      center: Offset(cx, mouthY), width: mW, height: mH);

    // 嘴巴光暈
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, mouthY), width: mW * 1.5, height: mH * 1.5),
      Paint()
        ..color = const Color(0x2040A0FF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 * sc));

    // 嘴巴本體（發光的橢圓）
    final mouthColor = eveState == EveState.speaking
        ? const Color(0xFF4FC3F7)  // 說話時亮藍
        : const Color(0xFF3A7BBF); // 平時深藍
    canvas.drawOval(mouthRect, Paint()..color = mouthColor);

    // (嘴巴內部保持乾淨，不加亮點)
  }

  @override
  bool shouldRepaint(FacePainter old) =>
      old.W != W ||
      old.pupilOffset != pupilOffset ||
      old.blinkScaleY != blinkScaleY ||
      old.eveState != eveState ||
      old.expression != expression ||
      old.eyeOpenness != eyeOpenness ||
      old.headTilt != headTilt;
}

// ══════════════════════════════════════════════════════════
// 記憶清單底部 Sheet（長按臉部呼出）
// ══════════════════════════════════════════════════════════
class _MemorySheet extends StatefulWidget {
  const _MemorySheet();

  @override
  State<_MemorySheet> createState() => _MemorySheetState();
}

class _MemorySheetState extends State<_MemorySheet> {
  List<MemoryEntry> _memories = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await MemoryDB.instance.getAll();
    if (mounted) setState(() { _memories = all; _loading = false; });
  }

  Future<void> _delete(int id) async {
    await MemoryDB.instance.delete(id);
    _load();
  }

  Future<void> _deleteAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text('清除全部記憶？', style: TextStyle(color: Colors.white)),
        content: const Text('這個動作無法復原。', style: TextStyle(color: Colors.white60)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消', style: TextStyle(color: Colors.white38))),
          TextButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('清除', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (confirmed == true) {
      await MemoryDB.instance.deleteAll();
      _load();
    }
  }

  Color _categoryColor(String cat) => switch (cat) {
    'person'     => const Color(0xFF64B5F6),
    'preference' => const Color(0xFFF48FB1),
    'plan'       => const Color(0xFF81C784),
    'event'      => const Color(0xFFFFD54F),
    'feeling'    => const Color(0xFFCE93D8),
    _            => const Color(0xFF90A4AE),
  };

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      maxChildSize: 0.90,
      minChildSize: 0.30,
      expand: false,
      builder: (_, controller) => Column(
        children: [
          // 拖拉把手
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // 標題列
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
            child: Row(
              children: [
                Text(
                  '小咪的記憶  ${_memories.isEmpty ? '' : '(${_memories.length})'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
                const Spacer(),
                if (_memories.isNotEmpty)
                  TextButton(
                    onPressed: _deleteAll,
                    child: const Text('清除全部',
                        style: TextStyle(color: Colors.redAccent, fontSize: 13)),
                  ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          // 清單
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                        color: Colors.white30, strokeWidth: 2))
                : _memories.isEmpty
                    ? const Center(
                        child: Text(
                          '小咪還沒有記憶\n跟她多聊聊吧',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Colors.white30,
                              fontSize: 15,
                              height: 1.8),
                        ),
                      )
                    : ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 24),
                        itemCount: _memories.length,
                        separatorBuilder: (context, index) =>
                            const Divider(color: Colors.white10, height: 1),
                        itemBuilder: (_, i) {
                          final m = _memories[i];
                          return ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            leading: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: _categoryColor(m.category)
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: _categoryColor(m.category)
                                        .withValues(alpha: 0.5),
                                    width: 0.8),
                              ),
                              child: Text(
                                m.categoryLabel,
                                style: TextStyle(
                                    color: _categoryColor(m.category),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500),
                              ),
                            ),
                            title: Text(
                              m.fact,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 14),
                            ),
                            subtitle: Text(
                              '${m.createdAt.month}/${m.createdAt.day}',
                              style: const TextStyle(
                                  color: Colors.white30, fontSize: 11),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.close,
                                  color: Colors.white24, size: 18),
                              onPressed: () =>
                                  m.id != null ? _delete(m.id!) : null,
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
