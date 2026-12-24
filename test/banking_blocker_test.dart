import 'package:flutter_test/flutter_test.dart';
import 'package:own_ai/security/banking_blocker.dart';

void main() {
  group('BankingBlocker package guard', () {
    test('blocks major Indian banking, UPI, and wallet packages', () {
      const blocked = [
        'com.google.android.apps.nbu.paisa.user',
        'com.phonepe.app',
        'net.one97.paytm',
        'in.org.npci.upiapp',
        'com.sbi.lotusintouch',
        'com.snapwork.hdfc',
        'com.csam.icici.bank.imobile',
        'com.axis.mobile',
        'com.msf.kbank.mobile',
        'com.dreamplug.androidapp',
        'in.amazon.mShop.android.shopping',
      ];
      for (final pkg in blocked) {
        expect(
          BankingBlocker.isPackageBlocked(pkg),
          isTrue,
          reason: 'Expected $pkg to be permanently blocked',
        );
      }
    });

    test('blocks suspicious finance keywords in package or app label', () {
      expect(BankingBlocker.isPackageBlocked('com.example.mybank'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.app', appLabel: 'Quick UPI Wallet'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.app', appLabel: 'Amazon Pay'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.yono.lite'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.fastloan'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.netbanking'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.paisa.app'), isTrue);
      expect(BankingBlocker.isPackageBlocked('com.acme.credclub'), isTrue);
    });

    test('allows Own AI and non-banking media apps without false positives', () {
      expect(BankingBlocker.isPackageBlocked('com.myagent'), isFalse);
      expect(BankingBlocker.isPackageBlocked('com.google.android.youtube', appLabel: 'YouTube'), isFalse);
      expect(BankingBlocker.isPackageBlocked('com.spotify.music', appLabel: 'Spotify'), isFalse);
      expect(BankingBlocker.isPackageBlocked('com.example.displaytool', appLabel: 'Display Settings'), isFalse);
      expect(BankingBlocker.isPackageBlocked('com.example.playback', appLabel: 'Media Playback'), isFalse);
    });
  });

  group('BankingBlocker sensitive text guard', () {
    test('detects OTP, PIN, MPIN, CVV, IFSC, and password patterns', () {
      const sensitiveSamples = [
        'Your OTP is 482910. Do not share.',
        'Please enter your UPI PIN to continue',
        'Enter PIN for transaction',
        'Set a new MPIN for login',
        'Card CVV is 321',
        'Your one time password is valid for 5 minutes',
        'IFSC: SBIN0001234',
        'Transfer to SBIN0004567 completed',
        'Enter your account password',
      ];
      for (final text in sensitiveSamples) {
        expect(
          BankingBlocker.containsSensitiveText(text).sensitive,
          isTrue,
          reason: 'Expected sensitive match for: "$text"',
        );
      }
    });

    test('ignores safe everyday messages', () {
      expect(
        BankingBlocker.containsSensitiveText('Hey, let us meet at 6 pm for tea!').sensitive,
        isFalse,
      );
      expect(
        BankingBlocker.containsSensitiveText('Play some relaxing Bengali music on YouTube.').sensitive,
        isFalse,
      );
      expect(BankingBlocker.containsSensitiveText('').sensitive, isFalse);
    });
  });
}
