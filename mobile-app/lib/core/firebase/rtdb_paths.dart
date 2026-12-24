/// Centralized Firebase Realtime Database paths according to the Aviora specification.
class RtdbPaths {
  static const String root = 'aviora';

  // Platform root
  static String platform() => '$root/platform';
  static String platformOrganizations() => '$root/platform/organizations';
  static String platformOrganization(String orgId) =>
      '$root/platform/organizations/$orgId';

  // Organizations root
  static String organizations() => '$root/organizations';
  static String organization(String orgId) => '$root/organizations/$orgId';
  static String organizationDetails(String orgId) =>
      '$root/organizations/$orgId/details';
  static String organizationCredentials(String orgId) =>
      '$root/organizations/$orgId/credentials';
  static String organizationStatus(String orgId) =>
      '$root/organizations/$orgId/status';
  static String organizationMembers(String orgId) =>
      '$root/organizations/$orgId/members';
  static String organizationMember(String orgId, String memberId) =>
      '$root/organizations/$orgId/members/$memberId';
  static String organizationMemberCredentials(String orgId, String memberId) =>
      '$root/organizations/$orgId/members/$memberId/credentials';
  static String organizationBases(String orgId) =>
      '$root/organizations/$orgId/bases';
  static String organizationBase(String orgId, String baseId) =>
      '$root/organizations/$orgId/bases/$baseId';
  static String organizationBaseCommands(String orgId, String baseId) =>
      '$root/organizations/$orgId/bases/$baseId/commands';
  static String organizationBaseCommand(
          String orgId, String baseId, String commandId) =>
      '$root/organizations/$orgId/bases/$baseId/commands/$commandId';
  static String organizationArus(String orgId) =>
      '$root/organizations/$orgId/arus';
  static String organizationAru(String orgId, String aruId) =>
      '$root/organizations/$orgId/arus/$aruId';
  static String organizationLocations(String orgId) =>
      '$root/organizations/$orgId/locations';
  static String organizationBaseNextAddress(String orgId, String networkId) =>
      '$root/organizations/$orgId/networks/$networkId/addressAllocation/baseNext';
  static String organizationAruNextAddress(String orgId, String networkId) =>
      '$root/organizations/$orgId/networks/$networkId/addressAllocation/aruNext';
  static String organizationReservations(String orgId, String networkId) =>
      '$root/organizations/$orgId/networks/$networkId/reservations';
  static String organizationReservation(
    String orgId,
    String networkId,
    String reservationId,
  ) =>
      '$root/organizations/$orgId/networks/$networkId/reservations/$reservationId';

  // Device registry root
  static String deviceRegistry() => '$root/deviceRegistry';
  static String baseRegistry() => '$root/deviceRegistry/bases';
  static String baseRegistryItem(String baseId) =>
      '$root/deviceRegistry/bases/$baseId';
  static String aruRegistry() => '$root/deviceRegistry/arus';
  static String aruRegistryItem(String aruId) =>
      '$root/deviceRegistry/arus/$aruId';

  // LoRa address allocation counters (atomic transaction targets)
  static String loraAllocation(String networkId) =>
      '$root/deviceRegistry/loraAllocation/$networkId';
  static String loraNextBaseAddress(String networkId) =>
      '$root/deviceRegistry/loraAllocation/$networkId/nextBaseAddress';
  static String loraNextAruAddress(String networkId) =>
      '$root/deviceRegistry/loraAllocation/$networkId/nextAruAddress';

  // Telemetry & commands
  static String telemetry(String orgId, String deviceId) =>
      '$root/telemetry/$orgId/$deviceId';
  static String commands(String baseId) => '$root/commands/$baseId';
}
