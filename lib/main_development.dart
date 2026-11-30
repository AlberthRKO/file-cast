import 'package:file_cast/app.dart';
import 'package:file_cast/bootstrap.dart';
import 'package:file_cast/core/config/config.dart';
import 'package:file_cast/core/di/dependency_injection.dart';
import 'package:provider/provider.dart';

void main() {
  Config.appFlavor = Flavor.development;
  bootstrap(
    (initialDarkMode) => MultiProvider(
      providers: DependencyInjection.providers(
        initialDarkMode: initialDarkMode,
      ),
      child: const App(),
    ),
  );
}
