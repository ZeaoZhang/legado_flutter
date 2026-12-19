import 'package:legado_ios/apis/network/cookie_manager.dart' as runtime_cookie;
import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/cookie.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/repositories/base_repository.dart';

String _cookieNameSummary(String cookie) {
  final names =
      cookie
          .split(';')
          .map((part) => part.trim().split('=').first.trim())
          .where((name) => name.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
  return names.join(',');
}

/// Cookie仓储类
///
/// 负责Cookie数据的持久化存储和检索
/// 用于管理书源登录状态
class CookieRepository extends BaseRepository {
  /// Constructor
  CookieRepository({super.databaseService});

  /// 获取指定URL的Cookie
  Future<Cookie?> getCookieByUrl(
    String url, {
    bool rethrowErrors = false,
  }) async {
    try {
      final manager = runtime_cookie.CookieManager();
      await manager.initialize();
      if (manager.hasStructuredCookies(url)) {
        final header = manager.getCookie(url);
        return header?.isNotEmpty == true
            ? Cookie(url: url, cookie: header!)
            : null;
      }
      final cookieString = await databaseService.getCookie(url);
      if (cookieString != null) {
        return Cookie(url: url, cookie: cookieString);
      }
      return null;
    } catch (e) {
      AppLogger.instance.error('获取Cookie失败', e);
      if (rethrowErrors) rethrow;
      return null;
    }
  }

  /// 获取指定域名的所有Cookie
  Future<List<Cookie>> getCookiesByDomain(String domain) async {
    try {
      final url = domain.contains('://') ? domain : 'https://$domain/';
      final manager = runtime_cookie.CookieManager();
      await manager.initialize();
      if (manager.hasStructuredCookies(url)) {
        final header = manager.getCookie(url);
        return header?.isNotEmpty == true
            ? [Cookie(url: url, cookie: header!)]
            : [];
      }
      final db = await databaseService.database;

      // [DEBUG] 打印查询参数
      AppLogger.instance.debug(
        '[COOKIE_REPO][DEBUG] getCookiesByDomain 查询域名: "$domain"',
      );
      AppLogger.instance.debug(
        '[COOKIE_REPO][DEBUG] SQL WHERE: url LIKE "%$domain%"',
      );

      final List<Map<String, dynamic>> maps = await db.query(
        'cookies',
        where: 'url LIKE ?',
        whereArgs: ['%$domain%'],
      );

      // [DEBUG] 打印查询结果
      AppLogger.instance.debug('[COOKIE_REPO][DEBUG] 查询返回 ${maps.length} 条记录');
      for (int i = 0; i < maps.length; i++) {
        final map = maps[i];
        final url = map['url'] as String?;
        final cookie = map['cookie'] as String?;
        AppLogger.instance.debug('[COOKIE_REPO][DEBUG] 记录[$i]: url="$url"');
        if (cookie != null && cookie.isNotEmpty) {
          AppLogger.instance.debug(
            '[COOKIE_REPO][DEBUG] 记录[$i]: cookie长度=${cookie.length}, '
            '键=${_cookieNameSummary(cookie)}',
          );
          if (cookie.contains('_csrfToken=')) {
            AppLogger.instance.debug(
              '[COOKIE_REPO][DEBUG] 记录[$i]: ✓ 包含 _csrfToken',
            );
          } else {
            AppLogger.instance.debug(
              '[COOKIE_REPO][DEBUG] 记录[$i]: ✗ 不包含 _csrfToken',
            );
          }
        } else {
          AppLogger.instance.debug(
            '[COOKIE_REPO][DEBUG] 记录[$i]: cookie为空或null',
          );
        }
      }

      final requestedHost = Uri.tryParse(url)?.host ?? domain;
      return maps
          .where((map) {
            final raw = map['url'] as String;
            final host = Uri.tryParse(
              raw.contains('://') ? raw : 'https://$raw',
            )?.host;
            return host == requestedHost ||
                host?.endsWith('.$requestedHost') == true;
          })
          .map((map) => Cookie.fromJson(map))
          .toList();
    } catch (e) {
      AppLogger.instance.error('获取域名Cookie失败', e);
      AppLogger.instance.debug('[COOKIE_REPO][DEBUG] 获取域名Cookie失败: $e');
      return [];
    }
  }

  /// 获取所有Cookie
  Future<List<Cookie>> getAllCookies() async {
    try {
      final db = await databaseService.database;
      final List<Map<String, dynamic>> maps = await db.query('cookies');
      return maps.map((map) => Cookie.fromJson(map)).toList();
    } catch (e) {
      AppLogger.instance.error('获取所有Cookie失败', e);
      return [];
    }
  }

  /// 保存Cookie
  Future<void> saveCookie(Cookie cookie) async {
    try {
      // [DEBUG] 打印保存的 cookie 信息
      AppLogger.instance.debug(
        '[COOKIE_REPO][DEBUG] saveCookie 保存 URL: "${cookie.url}"',
      );
      AppLogger.instance.debug(
        '[COOKIE_REPO][DEBUG] saveCookie cookie 长度: ${cookie.cookie.length}',
      );
      if (cookie.cookie.isNotEmpty) {
        AppLogger.instance.debug(
          '[COOKIE_REPO][DEBUG] saveCookie cookie键: '
          '${_cookieNameSummary(cookie.cookie)}',
        );
        if (cookie.cookie.contains('_csrfToken=')) {
          AppLogger.instance.debug(
            '[COOKIE_REPO][DEBUG] saveCookie ✓ 包含 _csrfToken',
          );
        } else {
          AppLogger.instance.debug(
            '[COOKIE_REPO][DEBUG] saveCookie ✗ 不包含 _csrfToken',
          );
        }
      }

      await databaseService.saveCookie(cookie.url, cookie.cookie);
      AppLogger.instance.debug('[COOKIE_REPO][DEBUG] saveCookie 保存成功');
    } catch (e) {
      AppLogger.instance.error('保存Cookie失败', e);
      AppLogger.instance.debug('[COOKIE_REPO][DEBUG] saveCookie 保存失败: $e');
      rethrow;
    }
  }

  /// 批量保存Cookie
  Future<void> saveCookies(List<Cookie> cookies) async {
    try {
      final db = await databaseService.database;
      final batch = db.batch();

      for (final cookie in cookies) {
        batch.insert(
          'cookies',
          cookie.toJson(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      await batch.commit(noResult: true);
    } catch (e) {
      AppLogger.instance.error('批量保存Cookie失败', e);
      rethrow;
    }
  }

  /// 更新Cookie
  Future<void> updateCookie(Cookie cookie) async {
    try {
      await databaseService.saveCookie(cookie.url, cookie.cookie);
    } catch (e) {
      AppLogger.instance.error('更新Cookie失败', e);
      rethrow;
    }
  }

  /// 删除指定URL的Cookie
  Future<void> deleteCookie(String url) async {
    try {
      await databaseService.deleteCookie(url);
    } catch (e) {
      AppLogger.instance.error('删除Cookie失败', e);
      rethrow;
    }
  }

  /// 删除指定域名的所有Cookie
  Future<void> deleteCookiesByDomain(String domain) async {
    try {
      final db = await databaseService.database;
      final rows = await db.query('cookies', columns: ['url']);
      final requestedHost =
          Uri.tryParse(
            domain.contains('://') ? domain : 'https://$domain',
          )?.host ??
          domain;
      final batch = db.batch();
      for (final row in rows) {
        final raw = row['url'] as String;
        final host = Uri.tryParse(
          raw.contains('://') ? raw : 'https://$raw',
        )?.host;
        if (host == requestedHost ||
            host?.endsWith('.$requestedHost') == true) {
          batch.delete('cookies', where: 'url = ?', whereArgs: [raw]);
        }
      }
      await batch.commit(noResult: true);
    } catch (e) {
      AppLogger.instance.error('删除域名Cookie失败', e);
      rethrow;
    }
  }

  /// Delete legacy cookie rows indexed by any of the exact supplied hosts.
  /// Unlike [deleteCookiesByDomain], this does not remove rows for sibling or
  /// descendant hosts when clearing one source's login state.
  Future<void> deleteCookiesForHosts(Iterable<String> hosts) async {
    final requestedHosts = hosts
        .map((raw) {
          final value = raw.trim();
          if (value.isEmpty) return '';
          final uri = Uri.tryParse(
            value.contains('://') ? value : 'https://$value',
          );
          return (uri?.host.isNotEmpty == true ? uri!.host : value)
              .toLowerCase()
              .replaceFirst(RegExp(r'^\.'), '');
        })
        .where((host) => host.isNotEmpty)
        .toSet();
    if (requestedHosts.isEmpty) return;

    try {
      final db = await databaseService.database;
      final rows = await db.query('cookies', columns: ['url']);
      final batch = db.batch();
      for (final row in rows) {
        final raw = row['url'] as String;
        final parsed = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
        if (parsed != null &&
            requestedHosts.contains(parsed.host.toLowerCase())) {
          batch.delete('cookies', where: 'url = ?', whereArgs: [raw]);
        }
      }
      await batch.commit(noResult: true);
    } catch (e) {
      AppLogger.instance.error('按主机删除Cookie失败', e);
      rethrow;
    }
  }

  /// 清空所有Cookie
  Future<void> clearAllCookies() async {
    try {
      final db = await databaseService.database;
      await db.delete('cookies');
    } catch (e) {
      AppLogger.instance.error('清空Cookie失败', e);
      rethrow;
    }
  }

  /// 检查URL是否有Cookie
  Future<bool> hasCookie(String url) async {
    try {
      final cookie = await getCookieByUrl(url);
      return cookie != null && cookie.hasCookie;
    } catch (e) {
      AppLogger.instance.error('检查Cookie失败', e);
      return false;
    }
  }

  /// 合并Cookie
  ///
  /// 将新的Cookie与现有Cookie合并
  Future<void> mergeCookie(String url, String newCookie) async {
    try {
      final existingCookie = await getCookieByUrl(url);

      if (existingCookie != null) {
        // 合并Cookie
        final existingMap = existingCookie.cookieMap;
        final newMap = Cookie(url: url, cookie: newCookie).cookieMap;

        // 新Cookie覆盖旧Cookie
        existingMap.addAll(newMap);

        final mergedCookie = Cookie(
          url: url,
          cookie: Cookie.fromMap(existingMap),
        );
        await saveCookie(mergedCookie);
      } else {
        // 直接保存新Cookie
        await saveCookie(Cookie(url: url, cookie: newCookie));
      }
    } catch (e) {
      AppLogger.instance.error('合并Cookie失败', e);
      rethrow;
    }
  }

  /// 获取Cookie统计信息
  Future<Map<String, int>> getCookieStatistics() async {
    try {
      final db = await databaseService.database;

      final totalCount = await db.rawQuery(
        'SELECT COUNT(*) as count FROM cookies',
      );
      final total = totalCount.first['count'] as int;

      // 统计有效Cookie数量（非空）
      final validCount = await db.rawQuery(
        'SELECT COUNT(*) as count FROM cookies WHERE cookie != \'\'',
      );
      final valid = validCount.first['count'] as int;

      return {'total': total, 'valid': valid, 'empty': total - valid};
    } catch (e) {
      AppLogger.instance.error('获取Cookie统计失败', e);
      return {'total': 0, 'valid': 0, 'empty': 0};
    }
  }

  /// 清理过期或无效的Cookie
  Future<void> cleanupCookies() async {
    try {
      final db = await databaseService.database;

      // 删除空Cookie
      await db.delete('cookies', where: 'cookie = ?', whereArgs: ['']);

      // 可以扩展:解析Cookie过期时间并删除过期Cookie
    } catch (e) {
      AppLogger.instance.error('清理Cookie失败', e);
      rethrow;
    }
  }
}
