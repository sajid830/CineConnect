import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cineconnect/app/theme.dart';
import 'package:cineconnect/core/config/env_config.dart';
import 'package:cineconnect/core/utils/web_tab_sync.dart';
import 'package:cineconnect/features/talent/presentation/talent_portal_screen.dart';
import 'package:cineconnect/features/production_house/dashboard/dashboard_screen.dart';
import 'forgot_password_screen.dart';

class AuthScreen extends StatefulWidget {
  final String selectedRole;
  final bool initialIsLogin;
  final String? initialEmail;
  final String? successMessage;

  const AuthScreen({
    super.key,
    required this.selectedRole,
    this.initialIsLogin = true,
    this.initialEmail,
    this.successMessage,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool isLogin;
  bool isLoading = false;
  String? _inlineConfirmationMsg;

  bool get isProduction =>
      widget.selectedRole == 'production' ||
      widget.selectedRole == 'production_house' ||
      widget.selectedRole == 'production_hub';

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _mobileController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void initState() {
    super.initState();
    isLogin = widget.initialIsLogin;
    if (widget.initialEmail != null && widget.initialEmail!.isNotEmpty) {
      _emailController.text = widget.initialEmail!;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _mobileController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleAuth() async {
    setState(() => isLoading = true);
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text.trim();

    final isProduction = widget.selectedRole == 'production' ||
        widget.selectedRole == 'production_house' ||
        widget.selectedRole == 'production_hub';

    if (isLogin) {
      if (email.isEmpty || password.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter both email and password.'),
            backgroundColor: AppColors.error,
          ),
        );
        setState(() => isLoading = false);
        return;
      }
    } else {
      // Sign Up validation
      final name = _nameController.text.trim();
      final username = _usernameController.text.trim().toLowerCase();
      final mobile = _mobileController.text.trim();
      final confirmPassword = _confirmPasswordController.text.trim();

      // 1. All 6 fields required
      if (name.isEmpty ||
          username.isEmpty ||
          email.isEmpty ||
          mobile.isEmpty ||
          password.isEmpty ||
          confirmPassword.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please fill in all fields.'),
            backgroundColor: AppColors.error,
          ),
        );
        setState(() => isLoading = false);
        return;
      }

      final isProductionRole = widget.selectedRole == 'production' ||
          widget.selectedRole == 'production_house' ||
          widget.selectedRole == 'production_hub';

      if (isProductionRole) {
        // 2. Production House ID must be 3 letters, hyphen, 6 digits (e.g. SUN-213654)
        final idInput = _usernameController.text.trim();
        final idRegex = RegExp(r'^[A-Za-z]{3}-\d{6}$');
        if (!idRegex.hasMatch(idInput)) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Invalid Studio/Production House ID format. Must contain 3 letters, a hyphen, and 6 digits (e.g. SUN-213654).',
              ),
              backgroundColor: AppColors.error,
            ),
          );
          setState(() => isLoading = false);
          return;
        }
      } else {
        // 2. Username cannot contain spaces for Talent
        if (username.contains(' ')) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Username cannot contain spaces.'),
              backgroundColor: AppColors.error,
            ),
          );
          setState(() => isLoading = false);
          return;
        }
      }

      // 3. Email format validation
      final emailRegex = RegExp(r'^[^@]+@[^@]+\.[^@]+$');
      if (!emailRegex.hasMatch(email)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter a valid email address.'),
            backgroundColor: AppColors.error,
          ),
        );
        setState(() => isLoading = false);
        return;
      }

      // 4. Mobile number validation (at least 10 digits)
      final digitsOnly = mobile.replaceAll(RegExp(r'\D'), '');
      if (digitsOnly.length < 10) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Please enter a valid mobile number (at least 10 digits).'),
            backgroundColor: AppColors.error,
          ),
        );
        setState(() => isLoading = false);
        return;
      }

      // 5. Password length check
      if (password.length < 6) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Password must be at least 6 characters.'),
            backgroundColor: AppColors.error,
          ),
        );
        setState(() => isLoading = false);
        return;
      }

      // 6. Confirm password match
      if (password != confirmPassword) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Passwords do not match.'),
            backgroundColor: AppColors.error,
          ),
        );
        setState(() => isLoading = false);
        return;
      }
    }

    try {
      if (isLogin) {
        setPendingEmailVerification(false);
        // Sign In
        final response = await Supabase.instance.client.auth.signInWithPassword(
          email: email,
          password: password,
        );
        if (response.session != null && mounted) {
          final rawRole =
              (response.user?.userMetadata?['account_type'] as String?) ??
              (response.user?.userMetadata?['role'] as String?) ??
              '';
          final normalizedRole = rawRole.toLowerCase().trim();

          // Canonical verification: distinguish talent vs production_house
          final isUserProduction = normalizedRole == 'production' ||
              normalizedRole == 'production_house' ||
              normalizedRole == 'production_hub';
          final isUserTalent = normalizedRole == 'talent' ||
              normalizedRole == 'user';

          // Cross-role login protection:
          if (isProduction && !isUserProduction) {
            await Supabase.instance.client.auth.signOut();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Access Denied: This account is registered as Talent. Please sign in via the Talent interface.',
                  ),
                  backgroundColor: AppColors.error,
                  duration: Duration(seconds: 4),
                ),
              );
              setState(() => isLoading = false);
            }
            return;
          }

          if (!isProduction && !isUserTalent) {
            await Supabase.instance.client.auth.signOut();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Access Denied: This account is registered as a Production House. Please sign in via the Production House interface.',
                  ),
                  backgroundColor: AppColors.error,
                  duration: Duration(seconds: 4),
                ),
              );
              setState(() => isLoading = false);
            }
            return;
          }

          final goRouter = GoRouter.maybeOf(context);
          if (isProduction) {
            if (goRouter != null) {
              context.go('/production-house');
            } else {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const DashboardScreen()),
                (route) => false,
              );
            }
          } else {
            if (goRouter != null) {
              context.go('/talent');
            } else {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const TalentPortalScreen()),
                (route) => false,
              );
            }
          }
        }
      } else {
        // Sign Up: map selected role to canonical account_type and preserve role for UI
        final isProduction = widget.selectedRole == 'production' ||
            widget.selectedRole == 'production_house' ||
            widget.selectedRole == 'production_hub';
        final canonicalAccountType =
            isProduction ? 'production_house' : 'talent';

        final rawUsername = _usernameController.text.trim();
        final formattedUsername =
            isProduction ? rawUsername.toUpperCase() : rawUsername.toLowerCase();

        final Map<String, dynamic> metadata = {
          'account_type': canonicalAccountType,
          'role': widget.selectedRole,
          'full_name': _nameController.text.trim(),
          'username': formattedUsername,
          'studio_id': isProduction ? formattedUsername : null,
          'is_verified': isProduction ? true : false,
          'mobile_number': _mobileController.text.trim(),
        };

        await Supabase.instance.client.auth.signUp(
          email: email,
          password: password,
          data: metadata,
          emailRedirectTo: EnvConfig.authCallbackUrl(isRecovery: false),
        );

        setPendingEmailVerification(false);

        if (mounted) {
          setState(() {
            isLogin = true;
            _passwordController.clear();
            _confirmPasswordController.clear();
            _inlineConfirmationMsg =
                'We have sent a confirmation mail to your email ($email). Please confirm your email and sign in.';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('We have sent a confirmation mail to your email.'),
              backgroundColor: AppColors.gold,
              duration: Duration(seconds: 4),
            ),
          );
        }
      }
    } on AuthException catch (e) {
      String message = e.message;
      final lowerMsg = message.toLowerCase();
      if (lowerMsg.contains('email not confirmed') ||
          lowerMsg.contains('not confirmed') ||
          lowerMsg.contains('unconfirmed')) {
        message =
            'Your email has not been confirmed yet. Please check your inbox and click the confirmation link sent to $email.';
      } else if (lowerMsg.contains('invalid login credentials') ||
          lowerMsg.contains('invalid credentials')) {
        message = 'Invalid email or password. Please verify and try again.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message,
                style: const TextStyle(color: AppColors.textPrimary)),
            backgroundColor: AppColors.error,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('An unexpected error occurred: $e',
                style: const TextStyle(color: AppColors.textPrimary)),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: _buildAuthView(),
    );
  }

  /// Unified Auth View for Sign In, Talent Sign Up, and Production House Sign Up
  Widget _buildAuthView() {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (Navigator.canPop(context)) {
                          Navigator.pop(context);
                        } else if (GoRouter.maybeOf(context) != null) {
                          context.go('/role-selection');
                        }
                      },
                      child: const Row(
                        children: [
                          Icon(Icons.arrow_back,
                              color: AppColors.textPrimary, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Choose Type',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Text(
                      'CINECONNECT',
                      style: TextStyle(
                        color: AppColors.gold,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),

                // Segmented Toggle
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => isLogin = true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color:
                                  isLogin ? AppColors.gold : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Sign In',
                              style: TextStyle(
                                color: isLogin
                                    ? Colors.black
                                    : AppColors.textMuted,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => isLogin = false),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: !isLogin
                                  ? AppColors.gold
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Sign Up',
                              style: TextStyle(
                                color: !isLogin
                                    ? Colors.black
                                    : AppColors.textMuted,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // Title & Subtitle (Left-aligned)
                Text(
                  isLogin
                      ? (isProduction
                          ? 'Welcome Back, Studio'
                          : 'Welcome Back')
                      : (isProduction
                          ? 'Register Production House'
                          : 'Create Talent Account'),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isLogin
                      ? (isProduction
                          ? 'Enter your studio credentials to access your production dashboard.'
                          : 'Enter your credentials to access your CineConnect dashboard.')
                      : (isProduction
                          ? 'Register your studio to post casting calls and hire top cinema talent.'
                          : 'Join the premier cinema and entertainment network.'),
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textMuted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),

                // Success Banner (e.g. after email verification redirect)
                if (widget.successMessage != null && isLogin) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.gold, width: 1.5),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            color: AppColors.gold, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.successMessage!,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],

                // Form Fields
                if (!isLogin) ...[
                  // 1. Full Name / Studio Name
                  _buildInputField(
                    controller: _nameController,
                    label: isProduction ? 'Studio / Production House Name' : 'Full Name',
                    hint: isProduction
                        ? 'e.g. Mythri Movie Makers'
                        : 'e.g. Jane Doe',
                  ),
                  const SizedBox(height: 20),

                  // 2. Username / ID
                  _buildInputField(
                    controller: _usernameController,
                    label: isProduction ? 'Studio / Production House ID' : 'Username',
                    hint: isProduction
                        ? 'e.g. SUN-213654'
                        : 'e.g. janedoe',
                  ),
                  const SizedBox(height: 20),

                  // 3. Email Address
                  _buildInputField(
                    controller: _emailController,
                    label: isProduction
                        ? 'Official Studio Email'
                        : 'Email Address',
                    hint: isProduction
                        ? 'e.g. contact@studio.com'
                        : 'e.g. jane@example.com',
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 20),

                  // 4. Mobile Number
                  _buildInputField(
                    controller: _mobileController,
                    label: isProduction
                        ? 'Contact Phone Number'
                        : 'Mobile Number',
                    hint: 'e.g. +91 9876543210',
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 20),

                  // 5. Password
                  _buildInputField(
                    controller: _passwordController,
                    label: 'Password',
                    hint: 'Password',
                    isPassword: true,
                    obscureText: _obscurePassword,
                    onToggleVisibility: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  const SizedBox(height: 20),

                  // 6. Confirm Password
                  _buildInputField(
                    controller: _confirmPasswordController,
                    label: 'Confirm Password',
                    hint: 'Confirm Password',
                    isPassword: true,
                    obscureText: _obscureConfirmPassword,
                    onToggleVisibility: () => setState(() =>
                        _obscureConfirmPassword = !_obscureConfirmPassword),
                  ),
                  const SizedBox(height: 32),
                ] else ...[
                  // Sign In Fields
                  _buildInputField(
                    controller: _emailController,
                    label: 'Email Address',
                    hint: 'Email Address',
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 20),

                  _buildInputField(
                    controller: _passwordController,
                    label: 'Password',
                    hint: 'Password',
                    isPassword: true,
                    obscureText: _obscurePassword,
                    showForgotPassword: true,
                    onToggleVisibility: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    onForgotPasswordTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ForgotPasswordScreen(
                            selectedRole: widget.selectedRole,
                            initialEmail: _emailController.text.trim(),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 32),
                ],

                // Submit Button
                ElevatedButton(
                  onPressed: isLoading ? null : _handleAuth,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: AppColors.gold,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.black,
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              isLogin ? 'Sign In' : 'Create Account',
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_forward_rounded,
                                color: Colors.black, size: 20),
                          ],
                        ),
                ),
                if (_inlineConfirmationMsg != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.gold.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.mark_email_read_outlined,
                          color: AppColors.gold,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _inlineConfirmationMsg!,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),

                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      isLogin
                          ? "Don't have an account? "
                          : "Already have an account? ",
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => isLogin = !isLogin),
                      child: Text(
                        isLogin ? 'Sign Up' : 'Sign In',
                        style: const TextStyle(
                            color: AppColors.goldLight,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool isPassword = false,
    bool obscureText = false,
    TextInputType keyboardType = TextInputType.text,
    bool showForgotPassword = false,
    VoidCallback? onToggleVisibility,
    VoidCallback? onForgotPasswordTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            if (showForgotPassword)
              GestureDetector(
                onTap: onForgotPasswordTap,
                child: const MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Text(
                    'Forgot Password?',
                    style: TextStyle(
                      color: AppColors.goldLight,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: controller,
          obscureText: isPassword && obscureText,
          keyboardType: keyboardType,
          cursorColor: AppColors.gold,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
            filled: true,
            fillColor: AppColors.surface,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.gold, width: 1.5),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.error),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.error, width: 1.5),
            ),
            suffixIcon: isPassword
                ? IconButton(
                    icon: Icon(
                      obscureText
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.textMuted,
                      size: 20,
                    ),
                    onPressed: onToggleVisibility,
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
