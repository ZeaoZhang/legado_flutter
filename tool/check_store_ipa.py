"""Validate plist data extracted by build_store_ipa.sh from one signed IPA."""

import datetime as dt
import plistlib
import re
import sys
from pathlib import Path
from xml.parsers.expat import ExpatError


def require(condition, field, action):
    if not condition:
        raise ValueError(f'{field}：{action}')


def load_plist(path):
    with path.open('rb') as stream:
        data = plistlib.load(stream)
    require(isinstance(data, dict), path.name, '应为字典，请重新导出 IPA。')
    return data


def authorizes(values, item):
    return isinstance(values, list) and item in values


def validate(stage, bundle, product, container):
    info = load_plist(stage / 'Info.plist')
    signed = load_plist(stage / 'signed.plist')
    profile = load_plist(stage / 'profile.plist')
    for key, expected in (
        ('CFBundleIdentifier', bundle),
        ('ReaderDistribution', 'app-store'),
        ('ReaderProProductID', product),
    ):
        require(info.get(key) == expected, key, '请核对发行配置后重新构建。')

    renew = '请在 Apple Developer 重新生成并安装对应 App ID 的 App Store 描述文件，然后重新归档导出。'
    allowed = profile.get('Entitlements')
    require(isinstance(allowed, dict), 'embedded.mobileprovision Entitlements', renew)
    expiration = profile.get('ExpirationDate')
    require(isinstance(expiration, dt.datetime) and expiration > dt.datetime.now(dt.timezone.utc).replace(tzinfo=None),
            'ExpirationDate', renew)
    require('ProvisionedDevices' not in profile and profile.get('ProvisionsAllDevices', False) is False,
            'ProvisionedDevices / ProvisionsAllDevices', renew)
    # Some release signatures omit get-task-allow altogether.
    require(allowed.get('get-task-allow') is False and signed.get('get-task-allow', False) is False,
            'get-task-allow', renew)
    team_key = 'com.apple.developer.team-identifier'
    team = signed.get(team_key)
    require(isinstance(team, str) and bool(team) and allowed.get(team_key) == team
            and authorizes(profile.get('TeamIdentifier'), team), team_key, renew)
    app_id = signed.get('application-identifier')
    suffix = '.' + bundle
    require(isinstance(app_id, str) and app_id.endswith(suffix)
            and authorizes(profile.get('ApplicationIdentifierPrefix'), app_id[:-len(suffix)])
            and allowed.get('application-identifier') == app_id, 'application-identifier', renew)
    require(authorizes(profile.get('DeveloperCertificates'), (stage / 'signer0').read_bytes()),
            'DeveloperCertificates', '请选择描述文件授权的 Apple Distribution 证书和私钥，再重新导出。')

    cloud_action = (f'请为同一 App ID 启用 iCloud / CloudKit 并关联运行时容器 {container}，'
                    f'{renew}')
    for key in ('com.apple.developer.icloud-container-identifiers',
                'com.apple.developer.ubiquity-container-identifiers'):
        require(signed.get(key) == [container] and authorizes(allowed.get(key), container), key, cloud_action)
    services_key = 'com.apple.developer.icloud-services'
    require(signed.get(services_key) == ['CloudKit'] and authorizes(allowed.get(services_key), 'CloudKit'),
            services_key, cloud_action)
    env_key = 'com.apple.developer.icloud-container-environment'
    require(signed.get(env_key) == 'Production'
            and (allowed.get(env_key) == 'Production' or authorizes(allowed.get(env_key), 'Production')),
            env_key, '请使用支持 Production CloudKit 的 App Store 描述文件重新导出。')


if __name__ == '__main__':
    try:
        stage, bundle, product, container = sys.argv[1:]
        require(re.fullmatch(r'iCloud\.[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*', container),
                'LEGADO_ICLOUD_CONTAINER_ID', '请提供 Apple Developer 中实际关联的 iCloud 容器 ID。')
        validate(Path(stage), bundle, product, container)
    except (OSError, ValueError, plistlib.InvalidFileException, ExpatError) as exc:
        sys.exit(f'IPA 发行检查失败：{exc}')
