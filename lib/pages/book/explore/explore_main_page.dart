import 'package:flutter/material.dart';
import 'package:legado_ios/pages/book/explore/explore_page.dart';

/// 发现主页面包装器
/// Aligned with Android ExploreFragment
/// 直接使用已有的 ExplorePage
class ExploreMainPage extends StatelessWidget {
  const ExploreMainPage({super.key});

  @override
  Widget build(BuildContext context) {
    // 使用已有的 ExplorePage，只是作为主界面的一个Tab
    return const ExplorePage();
  }
}
