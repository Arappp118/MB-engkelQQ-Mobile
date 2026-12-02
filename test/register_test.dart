import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mb_engkelqq_mobile/core/config/api_config.dart';
import 'package:mb_engkelqq_mobile/core/constants/api_constants.dart';
import 'package:mb_engkelqq_mobile/core/errors/api_exception.dart';
import 'package:mb_engkelqq_mobile/core/network/api_client.dart';
import 'package:mb_engkelqq_mobile/core/storage/secure_storage.dart';
import 'package:mb_engkelqq_mobile/features/auth/register_page.dart';
import 'package:mb_engkelqq_mobile/providers/auth_provider.dart';
import 'package:mb_engkelqq_mobile/services/auth_service.dart';
import 'package:provider/provider.dart';

class _InMemoryStorage implements SecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<void> clearAuth() async {
    _store.remove('auth_token');
    _store.remove('auth_user');
  }

  @override
  Future<void> clearBaseUrl() async {
    _store.remove('api_base_url');
  }

  @override
  Future<String?> getBaseUrl() async => _store['api_base_url'];

  @override
  Future<String?> getToken() async => _store['auth_token'];

  @override
  Future<String?> getUser() async => _store['auth_user'];

  @override
  Future<void> saveBaseUrl(String url) async {
    _store['api_base_url'] = url;
  }

  @override
  Future<void> saveToken(String token) async {
    _store['auth_token'] = token;
  }

  @override
  Future<void> saveUser(String userJson) async {
    _store['auth_user'] = userJson;
  }
}

class _FakeAuthService extends AuthService {
  bool shouldSucceed = true;
  String? lastName;
  String? lastEmail;
  String? lastPhone;

  @override
  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    String? phone,
    required String password,
    required String passwordConfirmation,
  }) async {
    lastName = name;
    lastEmail = email;
    lastPhone = phone;

    if (!shouldSucceed) {
      throw const ApiException(
        message: 'Email sudah terdaftar.',
        statusCode: 422,
      );
    }

    return {
      'token': 'fake-register-token-123',
      'user': {
        'id': 99,
        'name': name,
        'email': email,
        'role': 'customer',
      },
    };
  }
}

void main() {
  group('Register API, Provider & UI Tests', () {
    test('ApiConstants.register matches Laravel /auth/register route', () {
      expect(ApiConstants.register, '/auth/register');
    });

    test('AuthService.register posts payload and persists token + user', () async {
      final storage = _InMemoryStorage();
      final config = ApiConfig(storage: storage);
      late http.Request capturedRequest;

      final mockClient = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Registrasi berhasil',
            'data': {
              'user': {
                'id': 12,
                'name': 'Budi Santoso',
                'email': 'budi@motocare.test',
                'role': 'customer',
              },
              'token': 'sanctum-token-abc',
            },
          }),
          201,
        );
      });

      final client = ApiClient(
        storage: storage,
        config: config,
        httpClient: mockClient,
      );
      final service = AuthService(apiClient: client, storage: storage);

      final result = await service.register(
        name: 'Budi Santoso',
        email: 'budi@motocare.test',
        phone: '08123456789',
        password: 'password123',
        passwordConfirmation: 'password123',
      );

      expect(capturedRequest.method, 'POST');
      expect(capturedRequest.url.path, '/api/v1/auth/register');
      final body = jsonDecode(capturedRequest.body) as Map<String, dynamic>;
      expect(body['name'], 'Budi Santoso');
      expect(body['email'], 'budi@motocare.test');
      expect(body['phone'], '08123456789');
      expect(body['password'], 'password123');
      expect(body['password_confirmation'], 'password123');

      expect(result['token'], 'sanctum-token-abc');
      expect(await storage.getToken(), 'sanctum-token-abc');
      expect(await storage.getUser(), contains('budi@motocare.test'));
    });

    test('AuthProvider.register authenticates customer on success and resets loading', () async {
      final fakeService = _FakeAuthService();
      final provider = AuthProvider(authService: fakeService);

      final ok = await provider.register(
        name: 'Siti Aminah',
        email: 'siti@motocare.test',
        phone: '08129998887',
        password: 'password123',
        passwordConfirmation: 'password123',
      );

      expect(ok, isTrue);
      expect(provider.isAuthenticated, isTrue);
      expect(provider.role, 'customer');
      expect(provider.isLoading, isFalse);
      expect(provider.errorMessage, isNull);
    });

    test('AuthProvider.register sets errorMessage and stops loading on 422 failure', () async {
      final fakeService = _FakeAuthService()..shouldSucceed = false;
      final provider = AuthProvider(authService: fakeService);

      final ok = await provider.register(
        name: 'Siti Aminah',
        email: 'dup@motocare.test',
        password: 'password123',
        passwordConfirmation: 'password123',
      );

      expect(ok, isFalse);
      expect(provider.isAuthenticated, isFalse);
      expect(provider.isLoading, isFalse);
      expect(provider.errorMessage, contains('Email sudah terdaftar.'));
    });

    testWidgets('RegisterPage validates form inputs and submits valid registration', (tester) async {
      final fakeService = _FakeAuthService();
      final provider = AuthProvider(authService: fakeService);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: const MaterialApp(home: RegisterPage()),
        ),
      );

      // Submit empty form -> expect validation errors
      final submitBtn = find.text('Daftar Akun');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pump();

      expect(find.text('Nama lengkap wajib diisi.'), findsOneWidget);
      expect(find.text('Email wajib diisi.'), findsOneWidget);
      expect(find.text('Password wajib diisi.'), findsOneWidget);

      // Fill valid fields
      await tester.enterText(find.byType(TextFormField).at(0), 'Andi Wijaya');
      await tester.enterText(find.byType(TextFormField).at(1), 'andi@motocare.test');
      await tester.enterText(find.byType(TextFormField).at(2), '081377776666');
      await tester.enterText(find.byType(TextFormField).at(3), 'password123');
      await tester.enterText(find.byType(TextFormField).at(4), 'password123');

      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(fakeService.lastName, 'Andi Wijaya');
      expect(fakeService.lastEmail, 'andi@motocare.test');
      expect(fakeService.lastPhone, '081377776666');
      expect(provider.isAuthenticated, isTrue);
      expect(provider.role, 'customer');
    });
  });
}

