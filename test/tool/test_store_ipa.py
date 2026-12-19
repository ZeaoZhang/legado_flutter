import datetime as dt
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class StoreIpaValidationTest(unittest.TestCase):
    # Synthetic, unsigned plists: exercise the release gate's policy, not Apple trust.
    container = 'iCloud.org.test.reader'
    team = 'TESTTEAM01'
    bundle = 'org.test.reader'
    product = 'org.test.reader.pro'
    cloud = 'com.apple.developer.icloud-container-identifiers'
    ubiquity = 'com.apple.developer.ubiquity-container-identifiers'
    environment = 'com.apple.developer.icloud-container-environment'
    services = 'com.apple.developer.icloud-services'

    def setUp(self):
        self.info = {
            'CFBundleIdentifier': self.bundle,
            'ReaderDistribution': 'app-store',
            'ReaderProProductID': self.product,
        }
        self.signed = {
            'application-identifier': f'{self.team}.{self.bundle}',
            'com.apple.developer.team-identifier': self.team,
            'get-task-allow': False,
            self.environment: 'Production',
            self.cloud: [self.container],
            self.ubiquity: [self.container],
            self.services: ['CloudKit'],
        }
        self.profile = {
            'TeamIdentifier': [self.team],
            'ApplicationIdentifierPrefix': [self.team],
            'ExpirationDate': dt.datetime(2099, 1, 1),
            'DeveloperCertificates': [b'test signing certificate'],
            'Entitlements': {
                **self.signed,
                self.environment: ['Development', 'Production'],
                self.cloud: [self.container, 'iCloud.org.test.another'],
            },
        }

    def validate(self):
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            for name, value in [('Info', self.info), ('signed', self.signed), ('profile', self.profile)]:
                (stage / f'{name}.plist').write_bytes(plistlib.dumps(value))
            (stage / 'signer0').write_bytes(b'test signing certificate')
            return subprocess.run(
                [sys.executable, str(Path(__file__).resolve().parents[2] / 'tool/check_store_ipa.py'),
                 tmp, self.bundle, self.product, self.container],
                capture_output=True, text=True,
            )

    def assert_rejected(self, diagnostic):
        result = self.validate()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(diagnostic, result.stderr)

    def test_profile_can_authorize_more_containers_than_the_signed_app_uses(self):
        result = self.validate()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_signed_container_must_match_runtime_even_if_profile_agrees(self):
        self.signed[self.cloud] = ['iCloud.org.test.other']
        self.profile['Entitlements'][self.cloud] = self.signed[self.cloud]
        self.assert_rejected(self.cloud)

    def test_failed_gate_when_signed_entitlements_are_missing(self):
        self.signed = {}
        self.assert_rejected('com.apple.developer.team-identifier')

    def test_profile_without_production_authorization_is_not_uploadable(self):
        self.profile['Entitlements'][self.environment] = ['Development']
        self.assert_rejected(self.environment)

    def test_ad_hoc_profile_is_not_uploadable(self):
        self.profile['ProvisionedDevices'] = ['test-device']
        self.assert_rejected('ProvisionedDevices')

    def test_profile_wildcard_does_not_authorize_runtime_container(self):
        self.profile['Entitlements'][self.cloud] = ['*']
        self.assert_rejected(self.cloud)

    def test_profile_must_authorize_ubiquity_container(self):
        del self.profile['Entitlements'][self.ubiquity]
        self.assert_rejected(self.ubiquity)

    def test_development_cloudkit_environment_is_not_uploadable(self):
        self.signed[self.environment] = 'Development'
        self.assert_rejected(self.environment)

    def test_missing_signed_cloudkit_service_is_not_uploadable(self):
        del self.signed[self.services]
        self.assert_rejected(self.services)

    def test_expired_profile_is_not_uploadable(self):
        self.profile['ExpirationDate'] = dt.datetime(2000, 1, 1)
        self.assert_rejected('ExpirationDate')

    def test_profile_must_authorize_signing_certificate(self):
        self.profile['DeveloperCertificates'] = [b'another certificate']
        self.assert_rejected('DeveloperCertificates')

    def test_profile_for_another_application_is_not_uploadable(self):
        self.profile['Entitlements']['application-identifier'] = f'{self.team}.org.test.other'
        self.assert_rejected('application-identifier')

    def test_nonstore_ipa_is_not_uploadable(self):
        self.info['ReaderDistribution'] = 'sideload'
        self.assert_rejected('ReaderDistribution')


class StoreIpaEntrypointTest(unittest.TestCase):
    def test_archive_without_fresh_export_does_not_emit_an_upload_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tool').mkdir()
            script = root / 'tool/build_store_ipa.sh'
            shutil.copyfile(Path(__file__).resolve().parents[2] / 'tool/build_store_ipa.sh', script)
            flutter = root / 'flutter'
            # Flutter may exit zero after archiving even though export failed.
            flutter.write_text('#!/bin/sh\nexit 0\n')
            flutter.chmod(0o755)
            stale = root / 'build/ios/ipa/Legado.ipa'
            stale.parent.mkdir(parents=True)
            stale.touch()
            os.utime(stale, (1, 1))
            env = dict(os.environ, PATH=f'{root}{os.pathsep}{os.environ["PATH"]}',
                       LEGADO_BUNDLE_ID='org.test.reader', LEGADO_PRO_PRODUCT_ID='org.test.reader.pro',
                       LEGADO_STORE_PUBLISHER='Test', LEGADO_STORE_URL='https://example.test',
                       LEGADO_SUPPORT_URL='https://example.test', LEGADO_PRIVACY_POLICY_URL='https://example.test',
                       LEGADO_ICLOUD_CONTAINER_ID='iCloud.org.test.reader')
            result = subprocess.run(['bash', str(script)], env=env, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stdout, '')
            self.assertIn('未找到唯一且本次生成的 IPA', result.stderr)
            self.assertEqual(list((root / 'build/ios/store-validated').iterdir()), [])


if __name__ == '__main__':
    unittest.main()
