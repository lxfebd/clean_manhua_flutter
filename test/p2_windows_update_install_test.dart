import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/net/update_download_manager.dart';
import 'package:xingmanxia/net/update_checker.dart';

/// Windows 更新安装链回归：可见安装页 + 提前退出反馈 + 首次静默安装。
void main() {
  test('Windows 安装器不传 /S，/D 是最后一个参数', () {
    final args = UpdateDownloadManager.windowsInstallerArgs(r'C:\Apps\XingManXia');
    expect(args, [r'D:\C:\Apps\XingManXia'].map((_) => r'/D=C:\Apps\XingManXia'));
    expect(args.contains('/S'), isFalse,
        reason: '用户必须能看到安装页面，不能再静默下载后「什么都没发生」');
    expect(args.last, r'/D=C:\Apps\XingManXia');
  });

  test('安装器提前退出会留下可见错误，不直接退出 App', () {
    final src = File('lib/net/update_download_manager.dart').readAsStringSync();
    expect(src.contains('process.exitCode'), isTrue);
    expect(src.contains('安装器未能打开'), isTrue);
    expect(src.contains('即将打开安装页面，请按提示完成安装'), isTrue);
  });

  test('NSIS 首次安装无旧目录时也允许继续', () {
    final nsi = File('windows/installer.nsi').readAsStringSync();
    expect(nsi.contains(r'IfFileExists "$INSTDIR\*.*" 0 f2_old_moved'), isTrue,
        reason: '没有旧安装目录不是「应用仍在后台运行」；首次安装必须跳过备份');
    expect(nsi.contains('Section -Post'), isTrue);
    expect(nsi.contains(r'${PRODUCT_EXE}'), isTrue,
        reason: '安装成功后仍应启动新版');
  });

  test('Windows 资产兜底不会选中 SHA256SUMS / BUILD_INFO', () {
    final picked = UpdateChecker.pickAssetForPlatform(
      [
        {'name': 'SHA256SUMS.windows', 'browser_download_url': 'https://x/sums'},
        {'name': 'BUILD_INFO.windows.txt', 'browser_download_url': 'https://x/info'},
        {'name': 'xingmanxia-windows-1.6.0.zip', 'browser_download_url': 'https://x/zip'},
      ],
      platformKey: 'windows',
      prefer: '.exe',
    );
    expect(picked?.name, endsWith('.zip'));
    expect(picked?.url, 'https://x/zip');
  });

  test('206 缺少 Content-Range 也不能盲目续传', () {
    final src = File('lib/net/update_download_manager.dart').readAsStringSync();
    expect(src.contains('res.statusCode == 206 && received > 0 && crStart != received'),
        isTrue);
  });

  test('NSIS 显式 Unicode，中文安装路径不交给默认值猜', () {
    final nsi = File('windows/installer.nsi').readAsStringSync();
    expect(nsi.contains('Unicode true'), isTrue);
    expect(nsi.contains('\nUnicode true ——'), isFalse,
        reason: 'Unicode 必须是指令行，不能插进注释中间形成坏语法');
  });

  test('静默切换目录前必须离开 .new，否则新版改名必失败', () {
    final nsi = File('windows/installer.nsi').readAsStringSync();
    final temp = nsi.indexOf(r'SetOutPath "$TEMP"');
    final renameNew = nsi.indexOf(r'Rename "$INSTDIR.new" "$INSTDIR"');
    expect(temp, greaterThan(0));
    expect(renameNew, greaterThan(0));
    expect(temp, lessThan(renameNew),
        reason: '当前目录仍在 .new 时 Rename 必失败，退出码 3；这是用户看不到更新页面的真实根因之一');
  });

  test('Unicode 必须在任何页面/数据生成之前', () {
    final nsi = File('windows/installer.nsi').readAsStringSync();
    expect(nsi.indexOf('Unicode true'),
        lessThan(nsi.indexOf('!insertmacro MUI_PAGE_WELCOME')),
        reason: '字符集延迟到页面后会触发 NSIS 编译错误');
  });

  test('安装失败不再伪装成下载失败', () {
    final mgr = File('lib/net/update_download_manager.dart').readAsStringSync();
    expect(mgr.contains('final bool installFailed;'), isTrue);
    final dialog = File('lib/ui/widgets/update_download_dialog.dart')
        .readAsStringSync();
    expect(dialog.contains('安装未完成'), isTrue);
    expect(dialog.contains('即将打开安装页面，请按提示完成升级'), isTrue);
  });
}
