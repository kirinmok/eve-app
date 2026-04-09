/// ══════════════════════════════════════════════════════════════════
/// 哆啦A夢身體運動與表情動畫運算模型
/// 建立日期: 2026-03-03
/// 資料來源: 官方設定集、藤子·F·不二雄博物館、動畫原畫參考
/// viewBox: 500 x 1100（全身）/ 500 x 620（臉部）
/// 座標系: sc = canvasWidth / 500.0
/// ══════════════════════════════════════════════════════════════════
import 'dart:math';

// ══════════════════════════════════════════════════════════
// 一、官方數值設定（129.3 系列）
// ══════════════════════════════════════════════════════════
class DoraemonSpec {
  static const height = 129.3;       // cm
  static const weight = 129.3;       // kg
  static const chest = 129.3;        // cm
  static const headCirc = 129.3;     // cm
  static const footDiameter = 12.93; // cm
  static const power = 129.3;        // 馬力
  static const panicSpeed = 129.3;   // km/h（見到老鼠）
  static const normalSpeed = 12.0;   // km/h（50m/15s）
  static const jumpHeight = 129.3;   // cm（受驚時）
  static const hoverHeight = 3.0;    // mm（反重力懸浮）
  static const headBodyRatio = 2.0;  // 2 頭身
  static const birthday = '2112-09-03';
}

// ══════════════════════════════════════════════════════════
// 二、色彩定義
// ══════════════════════════════════════════════════════════
class DoraemonColors {
  static const int body = 0xFF00A0E9;      // 藍色外殼
  static const int face = 0xFFFFFFFF;      // 白色臉部+腹部
  static const int nose = 0xFFFF0000;      // 紅鼻子
  static const int collar = 0xFFFF0000;    // 紅項圈
  static const int bell = 0xFFFFD700;      // 金鈴鐺
  static const int bellGroove = 0xFFC8A800;// 鈴鐺凹槽
  static const int pocket = 0xFFFFFFFF;    // 四次元口袋
  static const int tail = 0xFFFF0000;      // 紅尾巴
  static const int outline = 0xFF000000;   // 輪廓線
  static const int tongue = 0xFFFF6B6B;    // 舌頭
  static const int tongueLine = 0xFFCC4444;// 舌頭中線
  static const int blush = 0x88FF9AB5;     // 腮紅
  static const int tear = 0xAA4FC3F7;      // 淚水
  static const int mouth = 0xFFCC0000;     // 嘴巴內部
}

// ══════════════════════════════════════════════════════════
// 三、全身座標資料庫（viewBox 500 x 1100）
// ══════════════════════════════════════════════════════════
class DoraemonBody {
  // ─── 頭部 ───────────────────────────────────────────
  static const headCX = 250.0;
  static const headCY = 220.0;
  static const headR = 200.0;

  // ─── 白色臉部橢圓 ──────────────────────────────────
  static const faceCX = 250.0;
  static const faceCY = 265.0;
  static const faceRX = 180.0;
  static const faceRY = 155.0;

  // ─── 眼睛 ───────────────────────────────────────────
  static const leftEyeCX = 195.0;
  static const leftEyeCY = 135.0;
  static const rightEyeCX = 305.0;
  static const rightEyeCY = 135.0;
  static const eyeRX = 55.0;
  static const eyeRY = 65.0;
  // 瞳孔
  static const leftPupilCX = 207.0;
  static const leftPupilCY = 153.0;
  static const rightPupilCX = 293.0;
  static const rightPupilCY = 153.0;
  static const pupilRX = 16.0;
  static const pupilRY = 22.0;

  // ─── 鼻子 ───────────────────────────────────────────
  static const noseCX = 250.0;
  static const noseCY = 200.0;
  static const noseR = 22.0;
  static const noseLineTop = 222.0;
  static const noseLineBottom = 351.0;

  // ─── 鬍子（內端, 外端）──────────────────────────────
  static const whiskers = [
    // 左上、左中、左下
    [190.0, 255.0, 68.0,  225.0],
    [187.0, 280.0, 60.0,  280.0],
    [190.0, 305.0, 68.0,  335.0],
    // 右上、右中、右下
    [310.0, 255.0, 432.0, 225.0],
    [313.0, 280.0, 440.0, 280.0],
    [310.0, 305.0, 432.0, 335.0],
  ];

  // ─── 項圈 ───────────────────────────────────────────
  static const collarL = 110.0;
  static const collarR = 390.0;
  static const collarT = 395.0;
  static const collarB = 425.0;

  // ─── 鈴鐺 ───────────────────────────────────────────
  static const bellCX = 250.0;
  static const bellCY = 420.0;
  static const bellR = 26.0;

  // ─── 身體（藍色橢圓）──────────────────────────────
  static const bodyCX = 250.0;
  static const bodyCY = 580.0;
  static const bodyRX = 175.0;
  static const bodyRY = 180.0;

  // ─── 白色腹部橢圓 ──────────────────────────────────
  static const bellyCX = 250.0;
  static const bellyCY = 590.0;
  static const bellyRX = 130.0;
  static const bellyRY = 140.0;

  // ─── 四次元口袋（半圓形）──────────────────────────
  static const pocketCX = 250.0;
  static const pocketCY = 600.0;
  static const pocketW = 120.0;  // 寬
  static const pocketH = 65.0;   // 深度（半圓高）

  // ─── 手臂 ───────────────────────────────────────────
  static const leftShoulderX = 85.0;
  static const leftShoulderY = 510.0;
  static const rightShoulderX = 415.0;
  static const rightShoulderY = 510.0;
  static const leftElbowX = 55.0;
  static const leftElbowY = 600.0;
  static const rightElbowX = 445.0;
  static const rightElbowY = 600.0;
  static const armWidth = 35.0;

  // ─── 手（圓球）──────────────────────────────────────
  static const leftHandCX = 60.0;
  static const leftHandCY = 680.0;
  static const rightHandCX = 440.0;
  static const rightHandCY = 680.0;
  static const handR = 30.0;

  // ─── 腿 ─────────────────────────────────────────────
  static const leftHipX = 185.0;
  static const leftHipY = 740.0;
  static const rightHipX = 315.0;
  static const rightHipY = 740.0;
  static const legWidth = 50.0;
  static const legLength = 80.0;

  // ─── 腳（扁橢圓）──────────────────────────────────
  static const leftFootCX = 170.0;
  static const leftFootCY = 840.0;
  static const rightFootCX = 330.0;
  static const rightFootCY = 840.0;
  static const footRX = 65.0;
  static const footRY = 25.0;

  // ─── 尾巴（背面，紅球）────────────────────────────
  static const tailBallCX = 250.0;
  static const tailBallCY = 680.0;
  static const tailBallR = 12.0;

  // ─── 比例 ───────────────────────────────────────────
  static const totalHeight = 860.0;  // 頭頂到腳底
}

// ══════════════════════════════════════════════════════════
// 四、表情資料庫
// ══════════════════════════════════════════════════════════
class ExpressionData {
  final String id;
  final String name;
  final String nameJP;

  // 眼睛參數
  final double eyeScaleX;     // 1.0 = 正常
  final double eyeScaleY;     // 1.0 = 正常
  final double lidY;          // 眼瞼壓下量
  final double pupilScale;    // 瞳孔縮放
  final bool closedEyes;      // 閉眼（弧線）
  final bool heartEyes;       // 愛心瞳孔

  // 嘴巴參數
  final double mouthWidth;    // 相對於 250 中心
  final double mouthOpenY;    // 嘴巴張開的控制點 Y
  final double mouthFill;     // 填色透明度 0~1
  final bool oMouth;          // O 形嘴
  final bool tongue;          // 舌頭

  // 鬍子參數
  final double whiskerAngle;  // 情緒角度偏移（弧度）

  // 附加效果
  final double blush;         // 腮紅透明度
  final bool tears;           // 淚水
  final bool sweatDrop;       // 汗滴
  final bool angerVein;       // 怒筋（十字）
  final bool zzz;             // 睡眠符號

  const ExpressionData({
    required this.id,
    required this.name,
    required this.nameJP,
    this.eyeScaleX = 1.0,
    this.eyeScaleY = 1.0,
    this.lidY = 0,
    this.pupilScale = 1.0,
    this.closedEyes = false,
    this.heartEyes = false,
    this.mouthWidth = 130.0,
    this.mouthOpenY = 410.0,
    this.mouthFill = 0,
    this.oMouth = false,
    this.tongue = false,
    this.whiskerAngle = 0,
    this.blush = 0,
    this.tears = false,
    this.sweatDrop = false,
    this.angerVein = false,
    this.zzz = false,
  });

  static const catalog = <String, ExpressionData>{
    'normal': ExpressionData(
      id: 'normal', name: '普通', nameJP: '普通',
    ),
    'happy': ExpressionData(
      id: 'happy', name: '開心', nameJP: '喜び',
      eyeScaleY: 0.3, lidY: 20, pupilScale: 0, closedEyes: true,
      mouthWidth: 190, mouthOpenY: 430, mouthFill: 1.0,
      whiskerAngle: -0.15,
    ),
    'bigSmile': ExpressionData(
      id: 'bigSmile', name: '大笑', nameJP: '大喜び',
      eyeScaleY: 0.25, lidY: 25, pupilScale: 0, closedEyes: true,
      mouthWidth: 240, mouthOpenY: 445, mouthFill: 1.0, tongue: true,
      whiskerAngle: -0.2, blush: 0.3,
    ),
    'angry': ExpressionData(
      id: 'angry', name: '生氣', nameJP: '怒り',
      eyeScaleY: 0.5, lidY: 18, pupilScale: 0.5,
      mouthWidth: 130, mouthOpenY: 378, mouthFill: 0,
      whiskerAngle: -0.3, angerVein: true,
    ),
    'crying': ExpressionData(
      id: 'crying', name: '哭泣', nameJP: '泣き',
      eyeScaleY: 0.4, lidY: 10, pupilScale: 0.4, closedEyes: true,
      mouthWidth: 120, mouthOpenY: 430, mouthFill: 1.0,
      whiskerAngle: 0.2, tears: true,
    ),
    'surprised': ExpressionData(
      id: 'surprised', name: '驚訝', nameJP: '驚き',
      eyeScaleX: 1.3, eyeScaleY: 1.4, pupilScale: 0.3,
      mouthWidth: 40, oMouth: true,
      whiskerAngle: -0.2, sweatDrop: true,
    ),
    'scared': ExpressionData(
      id: 'scared', name: '害怕', nameJP: '恐怖',
      eyeScaleX: 1.4, eyeScaleY: 1.5, pupilScale: 0.2,
      mouthWidth: 80, mouthOpenY: 420, mouthFill: 0.8,
      whiskerAngle: -0.25, sweatDrop: true,
    ),
    'sad': ExpressionData(
      id: 'sad', name: '悲傷', nameJP: '悲しみ',
      eyeScaleY: 0.7, lidY: 12, pupilScale: 0.7,
      mouthWidth: 100, mouthOpenY: 390, mouthFill: 0,
      whiskerAngle: 0.15,
    ),
    'bored': ExpressionData(
      id: 'bored', name: '無聊', nameJP: '退屈',
      eyeScaleY: 0.6, lidY: 0, pupilScale: 1.0,
      mouthWidth: 110, mouthOpenY: 378, mouthFill: 0,
      whiskerAngle: 0.1,
    ),
    'smug': ExpressionData(
      id: 'smug', name: '得意', nameJP: '得意',
      eyeScaleY: 0.5, lidY: 8, pupilScale: 0.6,
      mouthWidth: 85, mouthOpenY: 403, mouthFill: 0,
      whiskerAngle: -0.05,
    ),
    'love': ExpressionData(
      id: 'love', name: '喜愛', nameJP: '好き',
      pupilScale: 0, heartEyes: true,
      mouthWidth: 100, mouthOpenY: 408, mouthFill: 0,
      whiskerAngle: -0.15, blush: 0.53,
    ),
    'sleeping': ExpressionData(
      id: 'sleeping', name: '睡覺', nameJP: '眠り',
      pupilScale: 0, closedEyes: true,
      mouthWidth: 80, mouthOpenY: 395, mouthFill: 0,
      whiskerAngle: 0.15, zzz: true,
    ),
    'tongue': ExpressionData(
      id: 'tongue', name: '吐舌', nameJP: '舌出し',
      pupilScale: 0.8,
      mouthWidth: 150, mouthOpenY: 415, mouthFill: 0.8, tongue: true,
      whiskerAngle: -0.05,
    ),
    'thinking': ExpressionData(
      id: 'thinking', name: '思考', nameJP: '考え中',
      pupilScale: 0.8,
      mouthWidth: 44, mouthOpenY: 390, mouthFill: 0, oMouth: true,
      whiskerAngle: 0.0,
    ),
    'eating': ExpressionData(
      id: 'eating', name: '吃東西', nameJP: '食べ',
      eyeScaleY: 0.3, closedEyes: true,
      mouthWidth: 160, mouthOpenY: 430, mouthFill: 1.0,
      whiskerAngle: -0.1, blush: 0.2,
    ),
    'panic': ExpressionData(
      id: 'panic', name: '慌張', nameJP: 'パニック',
      eyeScaleX: 1.3, eyeScaleY: 1.4, pupilScale: 0.15,
      mouthWidth: 140, mouthOpenY: 425, mouthFill: 0.9,
      whiskerAngle: -0.25, sweatDrop: true,
    ),
    'proud': ExpressionData(
      id: 'proud', name: '自豪', nameJP: '自慢',
      eyeScaleY: 0.3, closedEyes: true,
      mouthWidth: 120, mouthOpenY: 410, mouthFill: 0,
      whiskerAngle: -0.1, blush: 0.15,
    ),
    'determined': ExpressionData(
      id: 'determined', name: '決心', nameJP: '決意',
      eyeScaleY: 0.7, pupilScale: 0.9,
      mouthWidth: 100, mouthOpenY: 390, mouthFill: 0,
      whiskerAngle: 0.0,
    ),
  };
}

// ══════════════════════════════════════════════════════════
// 五、鬍子動畫參數
// ══════════════════════════════════════════════════════════
class WhiskerAnimation {
  // 預設角度（度數，水平為 0）
  static const baseAngles = [
    20.0,   // 上鬍子：略上翹
    0.0,    // 中鬍子：水平
    -20.0,  // 下鬍子：略下垂
  ];

  // 各情緒的角度偏移（度數）
  static const emotionOffsets = <String, List<double>>{
    'normal':    [0, 0, 0],
    'happy':     [15, 10, 10],       // 整體上揚
    'bigSmile':  [20, 15, 15],       // 大幅上揚
    'angry':     [25, 15, 25],       // 豎起
    'scared':    [20, 5, -15],       // 展開（上翹+下垂=扇形）
    'crying':    [-15, -15, -20],    // 下垂
    'sad':       [-10, -10, -15],    // 微垂
    'surprised': [15, 5, -10],       // 展開
    'love':      [10, 8, 8],         // 微揚
    'sleeping':  [-5, -10, -15],     // 鬆弛下垂
    'bored':     [-5, -5, -8],       // 微垂
    'smug':      [5, 3, 0],          // 微揚
    'tongue':    [8, 5, 3],          // 微揚
    'thinking':  [5, -3, -5],        // 不對稱
    'panic':     [25, 10, -20],      // 大展開（炸毛）
  };

  // 波浪飄動參數
  static const idleWaveAmplitude = 4.0;   // px 振幅
  static const idleWaveSpeed = 2.5;        // 角速度
  static const angryTremble = 2.0;         // 生氣顫抖振幅（度）
  static const angryTrembleSpeed = 20.0;   // 生氣顫抖頻率
}

// ══════════════════════════════════════════════════════════
// 六、動作動畫資料庫
// ══════════════════════════════════════════════════════════

/// 關鍵幀定義
class AnimKeyframe {
  final double time;       // 0.0 ~ 1.0（標準化時間）
  final double bodyX;      // 身體 X 偏移
  final double bodyY;      // 身體 Y 偏移
  final double bodyRotate; // 身體旋轉（弧度）
  final double headTilt;   // 頭部額外傾斜（弧度）
  final double leftArmAngle;  // 左臂角度（0=垂下，正=前擺）
  final double rightArmAngle; // 右臂角度
  final double leftLegAngle;  // 左腿角度（0=直立，正=前踢）
  final double rightLegAngle;
  final double squash;     // 壓扁比 (1.0=正常, <1=壓扁, >1=拉長)

  const AnimKeyframe({
    required this.time,
    this.bodyX = 0,
    this.bodyY = 0,
    this.bodyRotate = 0,
    this.headTilt = 0,
    this.leftArmAngle = 0,
    this.rightArmAngle = 0,
    this.leftLegAngle = 0,
    this.rightLegAngle = 0,
    this.squash = 1.0,
  });

  /// 線性插值
  AnimKeyframe lerp(AnimKeyframe other, double t) {
    double l(double a, double b) => a + (b - a) * t;
    return AnimKeyframe(
      time: l(time, other.time),
      bodyX: l(bodyX, other.bodyX),
      bodyY: l(bodyY, other.bodyY),
      bodyRotate: l(bodyRotate, other.bodyRotate),
      headTilt: l(headTilt, other.headTilt),
      leftArmAngle: l(leftArmAngle, other.leftArmAngle),
      rightArmAngle: l(rightArmAngle, other.rightArmAngle),
      leftLegAngle: l(leftLegAngle, other.leftLegAngle),
      rightLegAngle: l(rightLegAngle, other.rightLegAngle),
      squash: l(squash, other.squash),
    );
  }
}

/// 動作片段（可循環或單次播放）
class AnimClip {
  final String id;
  final String name;
  final List<AnimKeyframe> keyframes;
  final bool loop;
  final double durationMs;

  const AnimClip({
    required this.id,
    required this.name,
    required this.keyframes,
    this.loop = false,
    this.durationMs = 1000,
  });

  /// 取得指定時間點的插值結果
  AnimKeyframe evaluate(double timeMs) {
    final t = loop
        ? (timeMs % durationMs) / durationMs
        : (timeMs / durationMs).clamp(0.0, 1.0);

    // 找到前後兩個關鍵幀
    AnimKeyframe? prev;
    AnimKeyframe? next;
    for (int i = 0; i < keyframes.length - 1; i++) {
      if (t >= keyframes[i].time && t <= keyframes[i + 1].time) {
        prev = keyframes[i];
        next = keyframes[i + 1];
        break;
      }
    }
    if (prev == null || next == null) return keyframes.last;

    final segT = (t - prev.time) / (next.time - prev.time);
    return prev.lerp(next, segT);
  }
}

/// 預定義動作庫
class DoraemonAnimations {
  // ─── 閒置呼吸 ──────────────────────────────────────
  static const idle = AnimClip(
    id: 'idle', name: '閒置呼吸', loop: true, durationMs: 3000,
    keyframes: [
      AnimKeyframe(time: 0.0,  bodyY: 0),
      AnimKeyframe(time: 0.25, bodyY: -3, squash: 1.01),
      AnimKeyframe(time: 0.5,  bodyY: 0),
      AnimKeyframe(time: 0.75, bodyY: 2, squash: 0.99),
      AnimKeyframe(time: 1.0,  bodyY: 0),
    ],
  );

  // ─── 行走循環 ──────────────────────────────────────
  static const walk = AnimClip(
    id: 'walk', name: '行走', loop: true, durationMs: 800,
    keyframes: [
      // 右腳前踏
      AnimKeyframe(time: 0.0,
        bodyX: 5, bodyY: 0,
        leftArmAngle: 0.25, rightArmAngle: -0.25,
        leftLegAngle: -0.2, rightLegAngle: 0.3),
      // 下沉
      AnimKeyframe(time: 0.125,
        bodyX: 3, bodyY: 8, squash: 0.97,
        leftArmAngle: 0.15, rightArmAngle: -0.15,
        leftLegAngle: -0.1, rightLegAngle: 0.2),
      // 經過
      AnimKeyframe(time: 0.25,
        bodyX: 0, bodyY: 4,
        leftArmAngle: 0, rightArmAngle: 0,
        leftLegAngle: 0, rightLegAngle: 0),
      // 抬升
      AnimKeyframe(time: 0.375,
        bodyX: -3, bodyY: -4, squash: 1.02,
        leftArmAngle: -0.15, rightArmAngle: 0.15,
        leftLegAngle: 0.1, rightLegAngle: -0.1),
      // 左腳前踏（鏡像）
      AnimKeyframe(time: 0.5,
        bodyX: -5, bodyY: 0,
        leftArmAngle: -0.25, rightArmAngle: 0.25,
        leftLegAngle: 0.3, rightLegAngle: -0.2),
      AnimKeyframe(time: 0.625,
        bodyX: -3, bodyY: 8, squash: 0.97,
        leftArmAngle: -0.15, rightArmAngle: 0.15,
        leftLegAngle: 0.2, rightLegAngle: -0.1),
      AnimKeyframe(time: 0.75,
        bodyX: 0, bodyY: 4,
        leftArmAngle: 0, rightArmAngle: 0,
        leftLegAngle: 0, rightLegAngle: 0),
      AnimKeyframe(time: 0.875,
        bodyX: 3, bodyY: -4, squash: 1.02,
        leftArmAngle: 0.15, rightArmAngle: -0.15,
        leftLegAngle: -0.1, rightLegAngle: 0.1),
      AnimKeyframe(time: 1.0,
        bodyX: 5, bodyY: 0,
        leftArmAngle: 0.25, rightArmAngle: -0.25,
        leftLegAngle: -0.2, rightLegAngle: 0.3),
    ],
  );

  // ─── 跑步循環 ──────────────────────────────────────
  static const run = AnimClip(
    id: 'run', name: '跑步', loop: true, durationMs: 500,
    keyframes: [
      AnimKeyframe(time: 0.0,
        bodyX: 8, bodyY: -5, bodyRotate: 0.15,
        leftArmAngle: 0.5, rightArmAngle: -0.5,
        leftLegAngle: -0.4, rightLegAngle: 0.5),
      AnimKeyframe(time: 0.25,
        bodyX: 0, bodyY: -12, bodyRotate: 0.15, squash: 1.03,
        leftArmAngle: 0, rightArmAngle: 0,
        leftLegAngle: 0, rightLegAngle: 0),
      AnimKeyframe(time: 0.5,
        bodyX: -8, bodyY: -5, bodyRotate: 0.15,
        leftArmAngle: -0.5, rightArmAngle: 0.5,
        leftLegAngle: 0.5, rightLegAngle: -0.4),
      AnimKeyframe(time: 0.75,
        bodyX: 0, bodyY: -12, bodyRotate: 0.15, squash: 1.03,
        leftArmAngle: 0, rightArmAngle: 0,
        leftLegAngle: 0, rightLegAngle: 0),
      AnimKeyframe(time: 1.0,
        bodyX: 8, bodyY: -5, bodyRotate: 0.15,
        leftArmAngle: 0.5, rightArmAngle: -0.5,
        leftLegAngle: -0.4, rightLegAngle: 0.5),
    ],
  );

  // ─── 跳躍 ──────────────────────────────────────────
  static const jump = AnimClip(
    id: 'jump', name: '跳躍', loop: false, durationMs: 800,
    keyframes: [
      // 蓄力壓縮
      AnimKeyframe(time: 0.0,  bodyY: 0, squash: 1.0),
      AnimKeyframe(time: 0.15, bodyY: 15, squash: 0.85,
        leftArmAngle: -0.2, rightArmAngle: -0.2),
      // 起跳
      AnimKeyframe(time: 0.3,  bodyY: -40, squash: 1.1,
        leftArmAngle: 0.5, rightArmAngle: 0.5),
      // 最高點
      AnimKeyframe(time: 0.5,  bodyY: -80, squash: 1.05,
        leftArmAngle: 0.7, rightArmAngle: 0.7,
        leftLegAngle: -0.2, rightLegAngle: -0.2),
      // 下落
      AnimKeyframe(time: 0.7,  bodyY: -30, squash: 1.0,
        leftArmAngle: 0.3, rightArmAngle: 0.3),
      // 著地壓縮
      AnimKeyframe(time: 0.85, bodyY: 10, squash: 0.88,
        leftArmAngle: -0.1, rightArmAngle: -0.1),
      // 回彈
      AnimKeyframe(time: 1.0,  bodyY: 0, squash: 1.0),
    ],
  );

  // ─── 蹲下 ──────────────────────────────────────────
  static const squat = AnimClip(
    id: 'squat', name: '蹲下', loop: false, durationMs: 400,
    keyframes: [
      AnimKeyframe(time: 0.0, bodyY: 0, squash: 1.0),
      AnimKeyframe(time: 0.5, bodyY: 30, squash: 0.8,
        leftArmAngle: -0.3, rightArmAngle: -0.3,
        leftLegAngle: 0.6, rightLegAngle: 0.6),
      AnimKeyframe(time: 1.0, bodyY: 40, squash: 0.75,
        leftArmAngle: -0.4, rightArmAngle: -0.4,
        leftLegAngle: 0.8, rightLegAngle: 0.8),
    ],
  );

  // ─── 轉身 ──────────────────────────────────────────
  static const turnAround = AnimClip(
    id: 'turnAround', name: '轉身', loop: false, durationMs: 600,
    keyframes: [
      AnimKeyframe(time: 0.0, bodyRotate: 0),
      AnimKeyframe(time: 0.3, bodyRotate: 0.5, headTilt: 0.1),
      AnimKeyframe(time: 0.6, bodyRotate: 1.57, headTilt: 0),  // 90度
      AnimKeyframe(time: 1.0, bodyRotate: 3.14),  // 180度（背面）
    ],
  );

  // ─── 掏口袋 ──────────────────────────────────────
  static const reachPocket = AnimClip(
    id: 'reachPocket', name: '掏口袋', loop: false, durationMs: 1200,
    keyframes: [
      AnimKeyframe(time: 0.0, rightArmAngle: 0),
      // 抬手
      AnimKeyframe(time: 0.2, rightArmAngle: 0.8, bodyRotate: -0.05),
      // 伸入口袋
      AnimKeyframe(time: 0.4, rightArmAngle: 1.2, bodyRotate: -0.08, bodyY: 5),
      // 翻找
      AnimKeyframe(time: 0.55, rightArmAngle: 1.1, bodyY: 3),
      AnimKeyframe(time: 0.7, rightArmAngle: 1.3, bodyY: 7),
      // 取出
      AnimKeyframe(time: 0.85, rightArmAngle: 0.6, bodyY: -5, squash: 1.03),
      // 展示
      AnimKeyframe(time: 1.0, rightArmAngle: 0.3, bodyY: 0),
    ],
  );

  // ─── 揮手 ──────────────────────────────────────────
  static const wave = AnimClip(
    id: 'wave', name: '揮手', loop: true, durationMs: 600,
    keyframes: [
      AnimKeyframe(time: 0.0,  rightArmAngle: 1.2),
      AnimKeyframe(time: 0.25, rightArmAngle: 1.5, headTilt: 0.05),
      AnimKeyframe(time: 0.5,  rightArmAngle: 1.2),
      AnimKeyframe(time: 0.75, rightArmAngle: 1.5, headTilt: -0.05),
      AnimKeyframe(time: 1.0,  rightArmAngle: 1.2),
    ],
  );

  // ─── 點頭 ──────────────────────────────────────────
  static const nod = AnimClip(
    id: 'nod', name: '點頭', loop: false, durationMs: 500,
    keyframes: [
      AnimKeyframe(time: 0.0,  headTilt: 0),
      AnimKeyframe(time: 0.3,  headTilt: 0.15),  // 頭往前傾
      AnimKeyframe(time: 0.6,  headTilt: -0.05),  // 微回彈
      AnimKeyframe(time: 1.0,  headTilt: 0),
    ],
  );

  // ─── 搖頭 ──────────────────────────────────────────
  static const shake = AnimClip(
    id: 'shake', name: '搖頭', loop: false, durationMs: 600,
    keyframes: [
      AnimKeyframe(time: 0.0,  bodyRotate: 0),
      AnimKeyframe(time: 0.2,  bodyRotate: -0.12),
      AnimKeyframe(time: 0.4,  bodyRotate: 0.12),
      AnimKeyframe(time: 0.6,  bodyRotate: -0.08),
      AnimKeyframe(time: 0.8,  bodyRotate: 0.05),
      AnimKeyframe(time: 1.0,  bodyRotate: 0),
    ],
  );

  /// 所有動作清單
  static const all = [
    idle, walk, run, jump, squat,
    turnAround, reachPocket, wave, nod, shake,
  ];
}

// ══════════════════════════════════════════════════════════
// 七、動畫時間軸建議（24fps 基準）
// ══════════════════════════════════════════════════════════
class AnimTiming {
  static const blink = 200;           // ms 眨眼
  static const walkStep = 500;        // ms 行走一步
  static const runStep = 330;         // ms 跑步一步
  static const expressionSwitch = 0;  // ms 表情切換（直接跳轉）
  static const pocketReach = 1200;    // ms 掏口袋
  static const jumpTotal = 800;       // ms 跳躍
  static const turnTotal = 600;       // ms 轉身
  static const takecopter = 500;      // ms 竹蜻蜓起飛
}
