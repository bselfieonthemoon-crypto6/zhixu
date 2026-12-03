const promotionChannels = <String, String>{
  'direct': '通用链接',
  'douyin': '抖音',
  'xiaohongshu': '小红书',
  'wechat': '微信',
  'bilibili': '哔哩哔哩',
  'weibo': '微博',
  'other': '其他平台',
};

bool isPromotionPreviewHost(String host) =>
    const {'localhost', '127.0.0.1', '::1', '10.0.2.2'}.contains(host);

Uri? promotionLink(String? baseUrl, {String? code, String source = 'direct'}) {
  final uri = Uri.tryParse(baseUrl?.trim() ?? '');
  if (uri == null ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      (uri.scheme != 'https' &&
          !(uri.scheme == 'http' && isPromotionPreviewHost(uri.host))) ||
      !promotionChannels.containsKey(source))
    return null;
  final referral = code?.trim().toUpperCase() ?? '';
  return uri.replace(
    path: uri.path.isEmpty ? '/' : uri.path,
    queryParameters: {if (referral.isNotEmpty) 'ref': referral, 'src': source},
    fragment: 'account',
  );
}

class PromotionInvite {
  const PromotionInvite({this.code, this.source});
  final String? code, source;

  static PromotionInvite? fromUri(Uri uri) {
    final raw = uri.queryParameters['ref']?.trim().toUpperCase() ?? '';
    final code = RegExp(r'^[A-Z0-9_-]{1,64}$').hasMatch(raw) ? raw : null;
    final rawSource = uri.queryParameters['src'];
    final source = promotionChannels.containsKey(rawSource) ? rawSource : null;
    return code == null && source == null
        ? null
        : PromotionInvite(code: code, source: source);
  }
}
