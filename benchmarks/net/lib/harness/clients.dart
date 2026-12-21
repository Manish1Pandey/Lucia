import '../clients/chopper_client.dart';
import '../clients/dio_client.dart';
import '../clients/getconnect_client.dart';
import '../clients/http_client.dart';
import '../clients/lucia_net_client.dart';
import '../clients/retrofit_client.dart';
import 'contract.dart';

typedef ClientFactory = ApiClient Function(ClientConfig c);

final Map<String, ClientFactory> allClients = {
  'lucia_net': LuciaNetClient.new,
  'http': HttpPackageClient.new,
  'dio': DioClient.new,
  'chopper': ChopperApiClient.new,
  'retrofit': RetrofitClient.new,
  'GetConnect': GetConnectClient.new,
};
