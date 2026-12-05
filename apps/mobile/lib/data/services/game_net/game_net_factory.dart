import 'game_net_transport.dart';
import 'lan_game_transport.dart';
import 'relay_game_transport.dart';
import 'wifi_direct_game_transport.dart';

/// Fabrique le backend correspondant au type d'invitation.
GameNetTransport createGameNetTransport(GameNetKind kind) {
  switch (kind) {
    case GameNetKind.lan:
      return LanGameTransport();
    case GameNetKind.wifiDirect:
      return WifiDirectGameTransport();
    case GameNetKind.relay:
      return RelayGameTransport();
  }
}
