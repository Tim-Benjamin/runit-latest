import 'package:runit_core/runit_core.dart';

import 'app.dart';

Future<void> main() => runRunit(kind: AppKind.user, app: const RunitUserApp());
