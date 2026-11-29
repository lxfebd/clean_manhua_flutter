import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:window_manager/window_manager.dart';

import 'error_logger.dart';
import 'http_client.dart';
import 'local_store.dart';
import 'update_manifest.dart';

/// GitHub Releases 上的最新版本信息。
class UpdateInfo {
  final String version;
  final String? notes;
  final String apkUrl;
  final String? tagName;

  /// 附件文件名（用于提示用户手动下载时确认文件）。
  final String? assetName;

  /// 更新清单给出的该附件期望 SHA-256（小写 hex）；无有效清单时为 null。
  final String? expectedSha256;

  /// 更新清单给出的该附件期望字节数；无有效清单时为 null。
  final int? expectedSize;

  /// 本次更新是否经过**签名清单**验证。false = 只有长度对账（历史 release
  /// 或清单缺失/验签失败），调用方不得据此自动安装，必须交由用户手动确认。
  final bool manifestVerified;

  /// 清单序号（单调递增，防回滚）。无有效清单时 null。
  final int? manifestSequence;

  const UpdateInfo({
    required this.version,
    this.notes,
    required this.apkUrl,
    this.tagName,
    this.assetName,
    this.expectedSha256,
    this.expectedSize,
    this.manifestVerified = false,
    this.manifestSequence,
  });
}

/// 选中的 release 附件（文件名 + 下载地址）。
class UpdateAsset {
  final String name;
  final String url;
  const UpdateAsset(this.name, this.url);
}

/// 版本更新检查：从 GitHub Releases 拉取最新版，与本机版本比对。
/// 数据源为公开仓库 lxfebd/clean_manhua_flutter 的 Releases API，无需鉴权。
class UpdateChecker {
  /// 仓库全名（owner/repo），写死为当前开源仓库。
  static const String repo = 'lxfebd/clean_manhua_flutter';

  /// GitHub 加速镜像（检查与下载共用一份事实）。空字符串 = 直连 GitHub，
  /// 位于链尾兜底。2026-10 实测：ghproxy.net 支持大文件+Range 且可达；
  /// ghfast.top 已失效但仍保留（网络环境变化后可能恢复，超时即自动跳过）。
  static const List<String> githubMirrors = <String>[
    'https://ghproxy.net/',
    'https://ghfast.top/',
    '',
  ];

  /// 检查阶段每次网络尝试的超时。API 直连实测 <1s；收紧到 8s 让降级链
  /// （HTML 直连 → 镜像）在 API 失败后能快速接棒，总失败路径不拖到 1 分钟。
  static const Duration _checkTimeout = Duration(seconds: 8);

  /// 本机版本号缓存（启动时从 PackageInfo 异步获取）。
  static String _cached = '';

  /// init 幂等守卫：版本号取过一次就不再重复读 PackageInfo。
  static bool _inited = false;

  /// 启动时调用：从系统 PackageInfo 读取真实版本号缓存起来。
  static Future<void> init() async {
    if (_inited) return;
    try {
      final info = await PackageInfo.fromPlatform();
      _cached = info.version;
      _inited = true;
    } catch (e) {
      ErrorLogger.instance.warn('UpdateChecker 读取本机版本号失败，可能影响更新判断: $e');
    }
  }

  /// 本机版本号。优先取启动时缓存的 PackageInfo 真实版本，
  /// 其次取构建时注入的 APP_VERSION（CI 通过 --dart-define 注入），
  /// 兜底用 1.0.0。
  static String currentVersion() {
    if (_cached.isNotEmpty) return _cached;
    const injected = String.fromEnvironment('APP_VERSION');
    if (injected.isNotEmpty) return injected;
    return '1.0.0';
  }

  /// 拉取最新 release 信息。若已是最新返回 null；网络/解析失败抛异常。
  static Future<UpdateInfo?> checkLatest({Duration? timeout}) async {
    if (kIsWeb) return null; // Web 端无自更新
    final t = timeout ?? _checkTimeout;
    Map<String, dynamic> json;
    try {
      final body = await Net.get(
        'https://api.github.com/repos/$repo/releases/latest',
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'xingmanxia-android',
        },
        timeout: t,
      );
      json = jsonDecode(body) as Map<String, dynamic>;
    } on HttpStatusException catch (e) {
      // GitHub API 未鉴权限流（60 次/小时/IP，共享出口 IP 极易触顶）。
      // 403/429 时降级抓 releases 网页（不占 API 配额），保证检查更新仍可用。
      if (e.statusCode == 403 || e.statusCode == 429) {
        ErrorLogger.instance.warn('更新检查 API 限流(HTTP ${e.statusCode})，降级网页抓取');
        return _checkLatestFromHtml(timeout: t);
      }
      // 真实失败（500/404 等）也降级网页抓取：API 状态异常不代表 release 不存在。
      ErrorLogger.instance.warn('更新检查 API 失败(HTTP ${e.statusCode})，降级网页抓取');
      return _checkLatestFromHtml(timeout: t);
    } on Exception catch (e) {
      // 网络层失败（超时/断连/被墙/证书）→ 同样降级网页抓取。API 直连被墙
      // 是常见场景，仅靠 403/429 降级会漏掉这类失败直接抛「检查更新失败」。
      ErrorLogger.instance.warn('更新检查 API 网络失败，降级网页抓取: $e');
      return _checkLatestFromHtml(timeout: t);
    }
    final tag = json['tag_name'] as String? ?? '';
    final version = tag.startsWith('v') ? tag.substring(1) : tag;

    // 按当前平台挑选附件：Windows→exe 安装包（无 exe 退让 zip）、macOS→dmg、Android→apk。
    final assets = json['assets'] as List<dynamic>? ?? const [];
    final picked = pickAssetForPlatform(
      assets,
      platformKey: currentPlatformKey(),
      // Windows 上「检查更新」要能静默覆盖安装，因此优先 .exe 安装包；
      // macOS 是 dmg（手动挂载）、Android 走 apk 分支，都不设优先后缀。
      prefer: Platform.isWindows ? '.exe' : null,
    );
    final apkUrl =
        picked?.url ??
        // 无附件时回退到 release body 里的直链
        _extractApkUrl(json['body'] as String?);

    if (apkUrl == null) {
      throw const FormatException('release 未找到可下载附件');
    }

    // 更新清单：签名过了才有约束力；缺失/验签失败都按「不可验证」处理。
    final manifest = await _fetchVerifiedManifest(assets, timeout: t);
    if (manifest != null) {
      final minApp = manifest.minApp;
      if (minApp != null &&
          minApp.isNotEmpty &&
          compareVersions(currentVersion(), minApp) < 0) {
        throw FormatException(
            '该版本要求从 v$minApp 及以上升级，请先安装中间版本');
      }
      if (!await _acceptManifestSequence(manifest.sequence, manifest.version)) {
        throw const FormatException('更新清单序号异常（疑似回滚），已拒绝');
      }
    }
    final exp = _manifestExpectation(manifest, picked?.name);

    final info = UpdateInfo(
      version: version,
      notes: json['body'] as String?,
      apkUrl: apkUrl,
      tagName: tag,
      assetName: picked?.name,
      expectedSha256: exp.sha256,
      expectedSize: exp.size,
      manifestVerified: exp.verified,
      manifestSequence: exp.sequence,
    );

    final cmp = compareVersions(version, currentVersion());
    return cmp > 0 ? info : null;
  }

  /// API 被限流/失败时的降级：直接抓取 GitHub releases 网页（不占 API 配额），
  /// 从 HTML 里的附件下载链接解析版本，再复用 [pickAssetForPlatform] 按平台挑选。
  /// 依次尝试镜像链：直连 github.com → 各镜像前缀（ghproxy/ghfast）——直连被墙
  /// 时镜像仍可拿到同一份 HTML。解析不到可用附件/版本时抛异常，由上层按
  /// 「检查更新失败」统一处理。
  static Future<UpdateInfo?> _checkLatestFromHtml({Duration? timeout}) async {
    final t = timeout ?? _checkTimeout;
    final html = await _fetchHtmlViaMirrors(t);
    final assets = parseReleasePageAssets(html);
    if (assets.isEmpty) {
      throw const FormatException('release 页面未找到可下载附件');
    }
    final picked = pickAssetForPlatform(
      assets,
      platformKey: currentPlatformKey(),
      prefer: Platform.isWindows ? '.exe' : null,
    );
    if (picked == null) {
      throw const FormatException('release 未找到可下载附件');
    }
    // 版本：取所选附件链接里的 tag（去 v 前缀）
    const marker = '/releases/download/';
    final idx = picked.url.indexOf(marker);
    if (idx < 0) {
      throw const FormatException('release 链接异常，无法解析版本');
    }
    final rest = picked.url.substring(idx + marker.length);
    final slash = rest.indexOf('/');
    final tag = slash < 0 ? rest : rest.substring(0, slash);
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    // 与 API 路径同一套清单校验（HTML 降级同样要能验签）。
    final manifest = await _fetchVerifiedManifest(assets, timeout: t);
    if (manifest != null) {
      final minApp = manifest.minApp;
      if (minApp != null &&
          minApp.isNotEmpty &&
          compareVersions(currentVersion(), minApp) < 0) {
        throw FormatException(
            '该版本要求从 v$minApp 及以上升级，请先安装中间版本');
      }
      if (!await _acceptManifestSequence(manifest.sequence, manifest.version)) {
        throw const FormatException('更新清单序号异常（疑似回滚），已拒绝');
      }
    }
    final exp = _manifestExpectation(manifest, picked.name);
    final cmp = compareVersions(version, currentVersion());
    return cmp > 0
        ? UpdateInfo(
          version: version,
          apkUrl: picked.url,
          assetName: picked.name,
          expectedSha256: exp.sha256,
          expectedSize: exp.size,
          manifestVerified: exp.verified,
          manifestSequence: exp.sequence,
        )
        : null;
  }

  /// 抓取 releases/latest 网页 HTML：直连 github.com → 各镜像前缀。
  /// 镜像前缀拼在 github.com URL 前（如 `https://ghproxy.net/https://github.com/...`），
  /// 镜像对 `/releases/latest` 返回 302 → 跟随重定向到具体 tag 页，附件链接
  /// 均可在结果 HTML 中解析。全部失败抛最后一条异常（含 HTTP 状态码/超时）。
  /// 复用 [Net.getBytesMirrors] 的顺序尝试/限流/失败透传，不再手写镜像循环。
  static Future<String> _fetchHtmlViaMirrors(Duration timeout) async {
    final urls = [
      for (final m in githubMirrors)
        m.isEmpty
            ? 'https://github.com/$repo/releases/latest'
            : '${m}https://github.com/$repo/releases/latest',
    ];
    final bytes = await Net.getBytesMirrors(
      urls,
      headers: {'User-Agent': 'xingmanxia-android'},
      timeout: timeout,
    );
    return utf8.decode(bytes);
  }

  /// 拉取并验签该 release 的更新清单（`release-manifest.json`）。
  ///
  /// 清单本身也走镜像降级——**签名才是完整性依据**，镜像只是不可信传输层
  /// （与旧实现的本质差别：旧实现信长度，新实现信公钥签名）。
  /// 任何一步失败（附件缺失/验签失败/网络异常）都返回 null，由调用方按
  /// `manifestVerified = false` 走「不自动安装」分支——fail-closed。
  static Future<UpdateManifest?> _fetchVerifiedManifest(
    List<dynamic> assets, {
    required Duration timeout,
  }) async {
    String? url;
    for (final a in assets) {
      if (a is! Map) continue;
      if ((a['name'] as String?) == kUpdateManifestAssetName) {
        url = a['browser_download_url'] as String?;
        break;
      }
    }
    if (url == null || url.isEmpty) return null;
    final urls = [
      for (final m in githubMirrors) m.isEmpty ? url : '$m$url',
    ];
    try {
      final bytes = await Net.getBytesMirrors(
        urls,
        headers: {'User-Agent': 'xingmanxia-android'},
        timeout: timeout,
      );
      final manifest = UpdateManifest.tryParse(utf8.decode(bytes));
      if (manifest == null) {
        ErrorLogger.instance.warn(
            '更新清单不可信（缺失或验签失败）：$kUpdateManifestAssetName');
      }
      return manifest;
    } catch (e) {
      ErrorLogger.instance.warn('更新清单拉取失败，本次更新不可自动安装: $e');
      return null;
    }
  }

  /// 从有效清单提取某附件的期望完整性值。仅在清单有效**且含该附件**时
  /// `verified` 为 true；否则一律 false（调用方据此拒绝自动安装）。
  static ({String? sha256, int? size, bool verified, int? sequence})
      _manifestExpectation(UpdateManifest? manifest, String? assetName) {
    if (manifest == null || assetName == null) {
      return (sha256: null, size: null, verified: false, sequence: null);
    }
    final a = manifest.asset(assetName);
    if (a == null) {
      ErrorLogger.instance.warn('更新清单未包含附件 $assetName，无法校验其完整性');
      return (sha256: null, size: null, verified: false, sequence: manifest.sequence);
    }
    return (
      sha256: a.sha256,
      size: a.size,
      verified: true,
      sequence: manifest.sequence,
    );
  }

  /// 防回滚：清单序号必须单调。规则（用「序号 + 版本」双键，避免误伤）：
  /// - `sequence > last` → 接受并记录；
  /// - `sequence == last` 且 **version 相同** → 同一份清单的重复检查，接受
  ///   （用户会反复点「检查更新」，不能第二次就拒）；
  /// - `sequence < last` → 回滚攻击，拒绝；
  /// - `sequence == last` 但 version 不同 → 同一序号签了两份内容，拒绝。
  ///
  /// 读盘异常按放行处理——序号只是纵深防御，签名才是主闸门。
  static Future<bool> _acceptManifestSequence(
    int sequence,
    String version,
  ) async {
    const key = 'update_manifest_sequence';
    try {
      final raw = await LocalStore.readJson(key);
      final lastSeq = raw is Map ? (raw['seq'] as int? ?? 0) : 0;
      final lastVer = raw is Map ? (raw['version'] as String? ?? '') : '';
      final ok = manifestSequenceAcceptable(
        sequence,
        version,
        lastSeq: lastSeq,
        lastVer: lastVer,
      );
      if (!ok) {
        ErrorLogger.instance.warn(
            '更新清单序号/版本不被接受（seq=$sequence/$lastSeq, '
            'ver=$version/$lastVer）');
        return false;
      }
      if (sequence > lastSeq) {
        await LocalStore.writeJson(key, {'seq': sequence, 'version': version});
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  /// 序号/版本双键的纯判定（见 [_acceptManifestSequence] 的规则注释）。
  /// 抽成纯函数：不碰 LocalStore，单测直接覆盖全部路径。
  @visibleForTesting
  static bool manifestSequenceAcceptable(
    int sequence,
    String version, {
    required int lastSeq,
    required String lastVer,
  }) {
    if (sequence < lastSeq) return false; // 回滚攻击
    if (sequence == lastSeq && version != lastVer) return false; // 序号复用
    return true;
  }

  /// 从 GitHub releases 网页 HTML 中提取附件列表（name + browser_download_url），
  /// 形状与 GitHub API 的 assets 一致，可复用 [pickAssetForPlatform]。
  /// 附件下载链接形如 /owner/repo/releases/download/`<tag>`/`<name>`。
  @visibleForTesting
  static List<Map<String, dynamic>> parseReleasePageAssets(String html) {
    final assets = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final m in RegExp(r'releases/download/([^\s"?&]+)').allMatches(html)) {
      final path = m.group(1)!;
      final slash = path.indexOf('/');
      if (slash <= 0) continue;
      final rawName = path.substring(slash + 1);
      final name = Uri.decodeComponent(rawName);
      if (!name.contains('.')) continue;
      // 完整路径（tag + 文件名）拼 URL：GitHub 下载链接必须带 tag 段
      final url = 'https://github.com/$repo/releases/download/$path';
      if (seen.add(url)) {
        assets.add({'name': name, 'browser_download_url': url});
      }
    }
    return assets;
  }

  /// 当前平台的附件识别关键字：Windows→'-windows'、macOS→'-macos'、其余（Android）→''。
  /// Web 无自更新，返回空串（调用方已按 kIsWeb 短路）。
  static String currentPlatformKey() {
    if (kIsWeb) return '';
    if (Platform.isWindows) return '-windows';
    if (Platform.isMacOS) return '-macos';
    return '';
  }

  /// 当前平台是否支持一键自动安装。
  /// Windows 走 NSIS 静默安装器（exe 附件），Android 拉起系统安装器；
  /// macOS 仍是 dmg 手动挂载，Web 无自更新，都不算自动。
  static bool get canAutoInstall =>
      !kIsWeb && (Platform.isWindows || Platform.isAndroid);

  /// 关闭应用（仅 Windows）。自动更新的前提：必须先退出自身，否则正在运行的
  /// exe 处于文件锁状态，安装器覆盖会失败。
  /// 用 window_manager.destroy() 走 WM_CLOSE → PostQuitMessage 正常退出链，
  /// 触发 Flutter 引擎完整清理，比直接 ExitProcess 干净。
  /// window_manager 是全平台依赖且已在 main.dart/desktop_fullscreen.dart 直接
  /// import，Web 构建不受影响；本方法只在 Windows 分支被调用。
  static Future<void> quit() async {
    if (Platform.isWindows) {
      await windowManager.destroy();
    }
  }

  /// 从 release 附件中按平台挑选下载项，找不到可下载附件返回 null。
  /// [platformKey] 非空时按平台关键字匹配文件名（如 -windows），
  /// 为空（Android）时取第一个 apk 附件。
  ///
  /// 同平台有多个候选时按 [prefer] 后缀优先 —— Windows 上同时挂了
  /// `...-windows-1.5.0-setup.exe`（安装包）和 `...-windows-1.5.0.zip`（免安装），
  /// 分 ABI 包文件名里的架构标记（用于区分通用包）。
  static const List<String> _abiMarkers = [
    'arm64-v8a',
    'armeabi-v7a',
    'x86_64',
    'x86',
  ];

  /// 优先 exe，因为 app 内可以静默覆盖安装；只有旧 release 没打 exe 时才退让给 zip。
  static UpdateAsset? pickAssetForPlatform(
    List<dynamic> assets, {
    required String platformKey,
    String? prefer,
  }) {
    // Android：优先「通用包」，其次任意 apk。
    //
    // Release 里会同时有：
    //   app-release.apk                    ← 通用包（全 ABI）
    //   app-arm64-v8a-release.apk          ← 分 ABI 包
    //   app-armeabi-v7a-release.apk
    // 旧实现「取第一个 .apk」依赖 GitHub 返回顺序，可能拿到错架构的分包
    // （armeabi-v7a 包装到 arm64 设备上虽能跑，但体积/性能都不是本意，
    // 反过来 64 位包装到 32 位设备会直接安装失败）。
    //
    // 判定「通用包」= 文件名不含任何 ABI 标记。
    if (platformKey.isEmpty) {
      UpdateAsset? anyApk;
      for (final a in assets) {
        final m = a as Map<String, dynamic>;
        final name = m['name'] as String? ?? '';
        if (!name.endsWith('.apk')) continue;
        final url = m['browser_download_url'] as String? ?? '';
        if (url.isEmpty) continue;
        final asset = UpdateAsset(name, url);
        final hasAbi = _abiMarkers.any(name.contains);
        if (!hasAbi) return asset; // 通用包，最优
        anyApk ??= asset; // 兜底：只有分包时也能更新
      }
      return anyApk;
    }

    UpdateAsset? fallback;
    for (final a in assets) {
      final m = a as Map<String, dynamic>;
      final name = m['name'] as String? ?? '';
      if (!name.contains(platformKey)) continue;
      // P2-27 之后 Release 还挂 SHA256SUMS.windows / BUILD_INFO.windows.txt。
      // Windows 兜底绝不能把这些文本文件当安装包；只接受真正的 exe/zip。
      if (platformKey == 'windows' &&
          !name.endsWith('.exe') &&
          !name.endsWith('.zip')) {
        continue;
      }
      final url = m['browser_download_url'] as String? ?? '';
      if (url.isEmpty) continue;
      final asset = UpdateAsset(name, url);
      if (prefer != null && name.endsWith(prefer)) return asset;
      fallback ??= asset;
    }
    return fallback;
  }

  /// 从 release body 文本中提取形如 https://xxx.apk 的直链。
  static String? _extractApkUrl(String? body) {
    if (body == null) return null;
    final m = RegExp(r'https?://[^\s\)\]]+\.apk').firstMatch(body);
    return m?.group(0);
  }

  /// 比较版本号（支持 1.2.3 与 1.2.3+4）。返回 >0 表示 a 更新。
  /// 语义：三段 `主.次.补丁` 先按数值比，若全等再比 `+build` 后缀——
  /// CI 多轮打包（1.2.3+4 → 1.2.3+5）应提示升级；build 缺失视为 0；
  /// build 非纯数字时按字符串比兜底（如 `1.0.0+dev` vs `1.0.0+rc`）。
  static int compareVersions(String a, String b) {
    final pa = a.split('.');
    final pb = b.split('.');
    final va = int.tryParse(pa.first) ?? 0;
    final vb = int.tryParse(pb.first) ?? 0;
    if (va != vb) return va - vb;
    final sa = pa.length >= 2 ? pa[1] : '0';
    final sb = pb.length >= 2 ? pb[1] : '0';
    final ma = int.tryParse(sa) ?? 0;
    final mb = int.tryParse(sb) ?? 0;
    if (ma != mb) return ma - mb;
    final ta = pa.length >= 3 ? pa[2].split('+').first : '0';
    final tb = pb.length >= 3 ? pb[2].split('+').first : '0';
    final ta2 = int.tryParse(ta) ?? 0;
    final tb2 = int.tryParse(tb) ?? 0;
    if (ta2 != tb2) return ta2 - tb2;
    // 三段相等时再比 build 元数据
    return _compareBuild(_extractBuild(a), _extractBuild(b));
  }

  /// 从版本号中提取 `+` 后的 build 元数据；无 build 返回空串。
  static String _extractBuild(String v) {
    final idx = v.indexOf('+');
    return idx < 0 ? '' : v.substring(idx + 1);
  }

  /// 比较两个 build 元数据：均为纯数字按数值比；否则按字符串比兜底；
  /// 一个为空视为 0（即「无 build」小于「有 build」）。
  static int _compareBuild(String a, String b) {
    final na = int.tryParse(a);
    final nb = int.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    // 一个有数字一个没有：有 build > 无 build
    if (na != null) return 1;
    if (nb != null) return -1;
    // 均非纯数字：字符串比；两者皆空则相等
    return a.compareTo(b);
  }

  /// 触发系统安装器安装 APK。
  static Future<void> installApk(String path) async {
    await const MethodChannel(
      'xingmanxia/install',
    ).invokeMethod('installApk', {'path': path});
  }
}
