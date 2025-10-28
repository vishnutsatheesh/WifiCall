import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Directionality(textDirection: TextDirection.ltr, child: HomePage()),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();

  IO.Socket? _socket;
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  String? _selfId;
  String? _currentTarget;
  List<dynamic> _peers = [];

  @override
  void initState() {
    super.initState();
    _initRenderers();
    _connectSocket();
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
  }

  Future<void> _connectSocket() async {
    // change to your local Node.js server IP (LAN IP of your laptop/PC)
    const String serverUrl = 'http://192.168.1.143:3000';

    _socket = IO.io(serverUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': true,
    });

    _socket!.onConnect((_) {
      debugPrint('Connected to signaling server');
    });

    _socket!.on('selfId', (data) {
      setState(() {
        _selfId = data;
      });
    });

    _socket!.on('peers', (data) {
      setState(() {
        _peers = data;
        print('peers >> ${_peers.length}>>');
      });
    });

    _socket!.on('offer', (data) async {
      debugPrint('Received offer from ${data['from']}');
      _currentTarget = data['from'];
      await _createPeerConnection();
      await _pc!.setRemoteDescription(
        RTCSessionDescription(data['sdp'], data['type']),
      );
      final answer = await _pc!.createAnswer();
      await _pc!.setLocalDescription(answer);
      _socket!.emit('answer', {
        'to': _currentTarget,
        'sdp': answer.sdp,
        'type': answer.type,
      });
    });

    _socket!.on('answer', (data) async {
      debugPrint('Received answer');
      await _pc!.setRemoteDescription(
        RTCSessionDescription(data['sdp'], data['type']),
      );
    });

    _socket!.on('ice-candidate', (data) async {
      debugPrint('Received ICE candidate');
      if (data == null) return;
      final candidateMap = data['candidate'];
      final candidate = RTCIceCandidate(
        candidateMap['candidate'],
        candidateMap['sdpMid'],
        candidateMap['sdpMLineIndex'],
      );
      await _pc?.addCandidate(candidate);
    });
  }

  Future<void> _createPeerConnection() async {
    if (_pc != null) return;

    final config = {
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
    };

    _pc = await createPeerConnection(config);

    _pc!.onIceCandidate = (candidate) {
      if (candidate == null) return;
      _socket?.emit('ice-candidate', {
        'to': _currentTarget,
        'candidate': {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      });
    };

    // Unified Plan → use onTrack
    _pc!.onTrack = (RTCTrackEvent event) async {
      debugPrint('onTrack: ${event.track?.kind}');
      if (event.streams.isNotEmpty) {
        _remoteRenderer.srcObject = event.streams[0];
      } else if (event.track != null) {
        final newStream = await createLocalMediaStream('remote');
        newStream.addTrack(event.track!);
        _remoteRenderer.srcObject = newStream;
      }
    };

    // get local media
    final mediaConstraints = {
      'audio': true,
      'video': {'facingMode': 'user'},
    };
    _localStream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
    _localRenderer.srcObject = _localStream;

    // add each track
    for (final track in _localStream!.getTracks()) {
      await _pc!.addTrack(track, _localStream!);
    }
  }

  Future<void> _callPeer(String peerId) async {
    _currentTarget = peerId;
    await _createPeerConnection();

    final offer = await _pc!.createOffer();
    await _pc!.setLocalDescription(offer);

    _socket!.emit('offer', {
      'to': peerId,
      'sdp': offer.sdp,
      'type': offer.type,
    });
  }

  void _hangUp() async {
    await _pc?.close();
    _pc = null;
    _currentTarget = null;
    setState(() {
      _remoteRenderer.srcObject = null;
    });
  }

  @override
  void dispose() {
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    _pc?.close();
    _socket?.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('LAN Voice + Video Call'),
        backgroundColor: Colors.black87,
      ),
      backgroundColor: Colors.grey.shade900,
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: RTCVideoView(_localRenderer, mirror: true)),
                Expanded(child: RTCVideoView(_remoteRenderer)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('Available Peers', style: TextStyle(color: Colors.white)),
          Wrap(
            children: _peers
                .where((p) => p != _selfId)
                .map(
                  (peer) => Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: ElevatedButton(
                      onPressed: () => _callPeer(peer),
                      child: Text('Call $peer'),
                    ),
                  ),
                )
                .toList(),
          ),
          ElevatedButton(
            onPressed: _hangUp,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
            ),
            child: const Text('Hang Up'),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
