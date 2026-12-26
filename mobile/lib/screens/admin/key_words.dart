import '../../api_client.dart';
import '../../l10n.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../plan/plan_save.dart' show planUncertain;

/// 伺服器的代碼換成白話。沒有對應的寫出代碼，方便查紀錄。
String keyCodeWords(String code) => switch (code) {
  'KEYRING_CONFIGURATION_FAILED' => trKey(
    'uiAdminKeysCodesKEYRINGCONFIGURATIONFAILED',
  ),
  'KEYRING_CHECK_FAILED' => trKey('uiAdminKeysCodesKEYRINGCHECKFAILED'),
  'KEYRING_DISABLED' => trKey('uiAdminKeysCodesKEYRINGDISABLED'),
  'BACKUP_NOT_CONFIRMED' => trKey('uiAdminKeysCodesBACKUPNOTCONFIRMED'),
  'ACTIVE_KEY_MISSING' => trKey('uiAdminKeysCodesACTIVEKEYMISSING'),
  'SCHEDULE_NOT_FOUND' => trKey('uiAdminKeysCodesSCHEDULENOTFOUND'),
  'INVALID_INSTANCE_COUNT' => trKey('uiAdminKeysCodesINVALIDINSTANCECOUNT'),
  'INVALID_ROTATION_SETTINGS' => trKey(
    'uiAdminKeysCodesINVALIDROTATIONSETTINGS',
  ),
  'ROTATION_BUSY' => trKey('uiAdminKeysCodesROTATIONBUSY'),
  'ROTATION_IN_PROGRESS' => trKey('uiAdminKeysCodesROTATIONINPROGRESS'),
  'ROTATION_BATCH_FAILED' => trKey('uiAdminKeysCodesROTATIONBATCHFAILED'),
  'ROTATION_RUN_FAILED' => trKey('uiAdminKeysCodesROTATIONRUNFAILED'),
  'RETRY_LIMIT_EXCEEDED' => trKey('uiAdminKeysCodesRETRYLIMITEXCEEDED'),
  'REPLICA_READINESS_FAILED' => trKey('uiAdminKeysCodesREPLICAREADINESSFAILED'),
  'REPLICA_READINESS_INCOMPLETE' => trKey(
    'uiAdminKeysCodesREPLICAREADINESSINCOMPLETE',
  ),
  'PENDING_KEY_SELF_TEST_FAILED' => trKey(
    'uiAdminKeysCodesPENDINGKEYSELFTESTFAILED',
  ),
  'NODE_STILL_RUNNING' => trKey('uiAdminKeysCodesNODESTILLRUNNING'),
  'DATABASE_UNAVAILABLE' => trKey('uiAdminKeysCodesDATABASEUNAVAILABLE'),
  _ => trKey('uiAdminKeysCodesOther', {'code': code}),
};

/// 這一支的錯誤說明是英文，依代碼換掉。不確定有沒有做完的錯誤維持原樣。
Future<T> explainKeys<T>(Future<T> Function() work) async {
  try {
    return await work();
  } on ApiException catch (error) {
    if (planUncertain(error) || !RegExp(r'^[A-Z_]+$').hasMatch(error.code)) {
      rethrow;
    }
    throw AddRefusal(keyCodeWords(error.code));
  }
}

String keyAboutWords(String purpose) => switch (purpose) {
  'jwt' => trKey('uiAdminKeysAboutJwt'),
  'photo' => trKey('uiAdminKeysAboutPhoto'),
  _ => trKey('uiAdminKeysAboutApiToken'),
};
