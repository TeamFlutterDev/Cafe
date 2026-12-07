import '../pos_backend.dart';
import 'local_auth_api.dart';
import 'local_backend_base.dart';
import 'local_billing_api.dart';
import 'local_catalog_api.dart';
import 'local_company_api.dart';
import 'local_inventory_api.dart';
import 'local_orders_api.dart';

/// The app's backend when a restaurant runs its own MySQL server (Local
/// mode). Same methods and return shapes as the Cloud backend, so no screen
/// knows which one it is talking to; the work is split by area in the
/// `local_*_api.dart` files.
class LocalMySqlBackend extends LocalBackendBase
    with
        LocalAuthApi,
        LocalCompanyApi,
        LocalCatalogApi,
        LocalOrdersApi,
        LocalBillingApi,
        LocalInventoryApi
    implements PosBackend {
  LocalMySqlBackend(super.db);
}
