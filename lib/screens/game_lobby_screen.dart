
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'role_reveal_screen.dart';

class GameLobbyScreen extends StatefulWidget {
  final String? initialRoomCode;

  const GameLobbyScreen({
    super.key,
    this.initialRoomCode,
  });

  @override
  State<GameLobbyScreen> createState() => _GameLobbyScreenState();
}

class _GameLobbyScreenState extends State<GameLobbyScreen> {
  final FirebaseFirestore db = FirebaseFirestore.instance;
  final FirebaseAuth auth = FirebaseAuth.instance;
  final TextEditingController codeController = TextEditingController();

  String? roomCode;
  String username = 'Player';

  int maxPlayers = 6;
  int submissionRounds = 3;
  bool isLoading = false;

  String get uid => auth.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    roomCode = widget.initialRoomCode;
    loadUsername();
  }

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  // LOAD USERNAME
  Future<void> loadUsername() async {
    try {
      final doc = await db.collection('users').doc(uid).get();

      if (!mounted) return;

      setState(() {
        username = doc.data()?['username'] ?? 'Player';
      });
    } catch (e) {
      debugPrint('Username loading error: $e');
    }
  }

  // GENERATE ROOM CODE
  String generateCode() {
    const characters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();

    return List.generate(
      6,
          (_) => characters[random.nextInt(characters.length)],
    ).join();
  }

  // CREATE ROOM
  Future<void> createRoom() async {
    setState(() => isLoading = true);

    try {
      String code = generateCode();
      final rooms = db.collection('rooms');

      while ((await rooms.doc(code).get()).exists) {
        code = generateCode();
      }

      final roomRef = rooms.doc(code);
      final batch = db.batch();

      batch.set(roomRef, {
        'roomCode': code,
        'hostId': uid,
        'hostName': username,
        'maxPlayers': maxPlayers,
        'playerCount': 1,
        'status': 'waiting',
        'submissionRounds': submissionRounds,
        'currentSubmissionRound': 1,
        'submissionComplete': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      batch.set(roomRef.collection('players').doc(uid), {
        'uid': uid,
        'username': username,
        'joinedAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();

      if (!mounted) return;

      setState(() {
        roomCode = code;
      });

      showMessage('Room created! Code: $code');
    } catch (e) {
      if (!mounted) return;
      showMessage('Could not create room: $e');
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  // JOIN ROOM
  Future<void> joinRoom() async {
    final code = codeController.text.trim().toUpperCase();

    if (code.length != 6) {
      showMessage('Enter a valid 6-character room code.');
      return;
    }

    setState(() => isLoading = true);

    try {
      final roomRef = db.collection('rooms').doc(code);
      final playerRef = roomRef.collection('players').doc(uid);

      await db.runTransaction((transaction) async {
        final roomSnapshot = await transaction.get(roomRef);

        if (!roomSnapshot.exists) {
          throw Exception('Room not found.');
        }

        final roomData = roomSnapshot.data()!;

        if (roomData['status'] != 'waiting') {
          throw Exception('Room is not accepting players.');
        }

        final playerSnapshot = await transaction.get(playerRef);

        if (!playerSnapshot.exists) {
          final currentCount =
              roomData['playerCount'] as int? ?? 0;

          final maximum =
              roomData['maxPlayers'] as int? ?? 4;

          if (currentCount >= maximum) {
            throw Exception('Room is full.');
          }

          transaction.set(playerRef, {
            'uid': uid,
            'username': username,
            'joinedAt': FieldValue.serverTimestamp(),
          });

          transaction.update(roomRef, {
            'playerCount': currentCount + 1,
          });
        }
      });

      if (!mounted) return;

      setState(() {
        roomCode = code;
      });

      showMessage('Successfully joined room!');
    } catch (e) {
      if (!mounted) return;

      showMessage(
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  // UPDATE SUBMISSION ROUNDS
  Future<void> updateSubmissionRounds(int rounds) async {
    if (roomCode == null) return;

    try {
      final roomRef = db.collection('rooms').doc(roomCode);

      await roomRef.update({
        'submissionRounds': rounds,
        'currentSubmissionRound': 1,
        'submissionComplete': false,
      });

      if (!mounted) return;

      setState(() {
        submissionRounds = rounds;
      });

      showMessage('Submission rounds updated to $rounds.');
    } catch (e) {
      if (!mounted) return;
      showMessage('Could not update rounds: $e');
    }
  }

  // LEAVE ROOM
  Future<void> leaveRoom() async {
    if (roomCode == null) return;

    final code = roomCode!;

    setState(() => isLoading = true);

    try {
      final roomRef = db.collection('rooms').doc(code);

      await db.runTransaction((transaction) async {
        final roomSnapshot = await transaction.get(roomRef);

        if (!roomSnapshot.exists) return;

        final roomData = roomSnapshot.data()!;
        final playerRef = roomRef.collection('players').doc(uid);
        final playerSnapshot = await transaction.get(playerRef);

        if (!playerSnapshot.exists) return;

        transaction.delete(playerRef);

        final count = roomData['playerCount'] as int? ?? 1;

        if (roomData['hostId'] == uid) {
          transaction.update(roomRef, {
            'status': 'closed',
            'playerCount': count > 0 ? count - 1 : 0,
          });
        } else {
          transaction.update(roomRef, {
            'playerCount': count > 0 ? count - 1 : 0,
          });
        }
      });

      if (!mounted) return;

      setState(() {
        roomCode = null;
        codeController.clear();
      });

      showMessage('You left the room.');
    } catch (e) {
      if (!mounted) return;
      showMessage('Could not leave room: $e');
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  // START GAME AND ASSIGN ROLES
  Future<void> startGame() async {
    if (roomCode == null) return;

    setState(() => isLoading = true);

    try {
      final roomRef = db.collection('rooms').doc(roomCode);

      final roomSnapshot = await roomRef.get();

      if (!roomSnapshot.exists) {
        throw Exception('Room not found.');
      }

      final roomData = roomSnapshot.data()!;

      if (roomData['hostId'] != uid) {
        throw Exception('Only the host can start the game.');
      }

      if (roomData['status'] != 'waiting') {
        throw Exception('Game has already started.');
      }

      final selectedRounds =
          roomData['submissionRounds'] as int? ?? 3;

      if (selectedRounds != 2 && selectedRounds != 3) {
        throw Exception('Choose either 2 or 3 rounds.');
      }

      final playersSnapshot =
      await roomRef.collection('players').get();

      final players = playersSnapshot.docs;

      if (players.length < 4) {
        throw Exception('At least 4 players are required.');
      }

      if (players.length > 10) {
        throw Exception('Maximum 10 players allowed.');
      }

      // RELATED WORD PAIRS
      final wordPairs = [
        ['ELEPHANT', 'GIRAFFE'],
        ['TIGER', 'LION'],
        ['PIZZA', 'BURGER'],
        ['AIRPLANE', 'HELICOPTER'],
        ['HOSPITAL', 'CLINIC'],
        ['COMPUTER', 'LAPTOP'],
        ['RAINBOW', 'SUNSET'],
        ['CHOCOLATE', 'CANDY'],
      ];

      final random = Random.secure();

      final selectedPair =
      wordPairs[random.nextInt(wordPairs.length)];

      final secretWord = selectedPair[0];
      final impostorWord = selectedPair[1];

      final impostorIndex = random.nextInt(players.length);

      final batch = db.batch();

      // ASSIGN PRIVATE ROLES AND WORDS
      for (int i = 0; i < players.length; i++) {
        final roleRef = roomRef
            .collection('privateRoles')
            .doc(players[i].id);

        batch.set(roleRef, {
          'uid': players[i].id,
          'role': i == impostorIndex ? 'impostor' : 'player',
          'secretWord': i == impostorIndex
              ? impostorWord
              : secretWord,
        });
      }

      // RESET ROUND DATA AND START GAME
      batch.update(roomRef, {
        'status': 'playing',
        'submissionRounds': selectedRounds,
        'currentSubmissionRound': 1,
        'submissionComplete': false,
        'discussionEndsAt': FieldValue.delete(),
      });

      await batch.commit();

      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RoleRevealScreen(
            roomCode: roomCode!,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      showMessage(
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  // SHOW MESSAGE
  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05000D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF100020),
        title: const Text(
          'GAME LOBBY',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
          ),
        ),
      ),
      body: isLoading
          ? const Center(
        child: CircularProgressIndicator(
          color: Color(0xFFB026FF),
        ),
      )
          : roomCode == null
          ? buildJoinCreateScreen()
          : buildRoomScreen(roomCode!),
    );
  }

  // CREATE AND JOIN SCREEN
  Widget buildJoinCreateScreen() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 25),

          const Icon(
            Icons.groups,
            color: Color(0xFFB026FF),
            size: 75,
          ),

          const SizedBox(height: 15),

          const Text(
            'READY TO PLAY?',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Create a room or join your friends.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60),
          ),

          const SizedBox(height: 35),

          buildSectionTitle('CREATE A ROOM'),

          const SizedBox(height: 12),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: roomDecoration(),
            child: Column(
              children: [
                const Text(
                  'Maximum Players',
                  style: TextStyle(color: Colors.white),
                ),

                const SizedBox(height: 12),

                DropdownButtonFormField<int>(
                  initialValue: maxPlayers,
                  dropdownColor: const Color(0xFF160D22),
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Color(0xFF572080),
                      ),
                    ),
                  ),
                  items: List.generate(7, (index) {
                    final number = index + 4;

                    return DropdownMenuItem(
                      value: number,
                      child: Text('$number Players'),
                    );
                  }),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => maxPlayers = value);
                    }
                  },
                ),

                const SizedBox(height: 18),

                const Text(
                  'Word Submission Rounds',
                  style: TextStyle(color: Colors.white),
                ),

                const SizedBox(height: 12),

                DropdownButtonFormField<int>(
                  initialValue: submissionRounds,
                  dropdownColor: const Color(0xFF160D22),
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Color(0xFF572080),
                      ),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 2,
                      child: Text('2 Rounds'),
                    ),
                    DropdownMenuItem(
                      value: 3,
                      child: Text('3 Rounds'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => submissionRounds = value);
                    }
                  },
                ),

                const SizedBox(height: 18),

                buildButton(
                  'CREATE ROOM',
                  Icons.add,
                  createRoom,
                ),
              ],
            ),
          ),

          const SizedBox(height: 30),

          buildSectionTitle('JOIN A ROOM'),

          const SizedBox(height: 12),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: roomDecoration(),
            child: Column(
              children: [
                TextField(
                  controller: codeController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  style: const TextStyle(
                    color: Colors.white,
                    letterSpacing: 4,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'ENTER ROOM CODE',
                    hintStyle: TextStyle(color: Colors.white38),
                    counterStyle: TextStyle(color: Colors.white54),
                    prefixIcon: Icon(
                      Icons.key,
                      color: Color(0xFFB026FF),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Color(0xFF572080),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                buildButton(
                  'JOIN ROOM',
                  Icons.login,
                  joinRoom,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // LIVE ROOM SCREEN
  Widget buildRoomScreen(String code) {
    final roomRef = db.collection('rooms').doc(code);

    return StreamBuilder<DocumentSnapshot>(
      stream: roomRef.snapshots(),
      builder: (context, roomSnapshot) {
        if (roomSnapshot.hasError) {
          return const Center(
            child: Text(
              'Unable to load room.',
              style: TextStyle(color: Colors.white),
            ),
          );
        }

        if (!roomSnapshot.hasData ||
            !roomSnapshot.data!.exists) {
          return const Center(
            child: CircularProgressIndicator(
              color: Color(0xFFB026FF),
            ),
          );
        }

        final roomData =
        roomSnapshot.data!.data() as Map<String, dynamic>;

        final isHost = roomData['hostId'] == uid;
        final maximum = roomData['maxPlayers'] as int? ?? 6;
        final status = roomData['status'] as String? ?? 'waiting';

        final selectedRounds =
            roomData['submissionRounds'] as int? ?? 3;

        return StreamBuilder<QuerySnapshot>(
          stream: roomRef.collection('players').snapshots(),
          builder: (context, playersSnapshot) {
            if (playersSnapshot.hasError) {
              return const Center(
                child: Text(
                  'Unable to load players.',
                  style: TextStyle(color: Colors.white),
                ),
              );
            }

            if (!playersSnapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(
                  color: Color(0xFFB026FF),
                ),
              );
            }

            final players = playersSnapshot.data!.docs;
            final playerCount = players.length;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 15),

                  const Icon(
                    Icons.meeting_room,
                    color: Color(0xFFB026FF),
                    size: 65,
                  ),

                  const SizedBox(height: 15),

                  const Text(
                    'YOUR ROOM CODE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white60,
                      letterSpacing: 2,
                    ),
                  ),

                  const SizedBox(height: 10),

                  Text(
                    code,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFB026FF),
                      fontSize: 36,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 8,
                    ),
                  ),

                  const SizedBox(height: 12),

                  const Text(
                    'Share this code with your friends.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60),
                  ),

                  const SizedBox(height: 25),

                  // PLAYERS LIST
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: roomDecoration(),
                    child: Column(
                      children: [
                        Text(
                          'PLAYERS: $playerCount / $maximum',
                          style: const TextStyle(
                            color: Color(0xFFB026FF),
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 18),

                        ...players.map((player) {
                          final data =
                          player.data() as Map<String, dynamic>;

                          final playerName =
                              data['username'] ?? 'Player';

                          final playerIsHost =
                              data['uid'] == roomData['hostId'];

                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFF572080),
                              child: Icon(
                                Icons.person,
                                color: Colors.white,
                              ),
                            ),
                            title: Text(
                              playerName.toString(),
                              style: const TextStyle(
                                color: Colors.white,
                              ),
                            ),
                            trailing: playerIsHost
                                ? const Text(
                              'HOST',
                              style: TextStyle(
                                color: Color(0xFFB026FF),
                                fontWeight: FontWeight.bold,
                              ),
                            )
                                : null,
                          );
                        }),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // ROUND SELECTION
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: roomDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'WORD SUBMISSION ROUNDS',
                          style: TextStyle(
                            color: Color(0xFFB026FF),
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),

                        const SizedBox(height: 12),

                        if (isHost && status == 'waiting')
                          DropdownButtonFormField<int>(
                            initialValue: selectedRounds,
                            dropdownColor: const Color(0xFF160D22),
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              enabledBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                  color: Color(0xFF572080),
                                ),
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 2,
                                child: Text('2 Rounds'),
                              ),
                              DropdownMenuItem(
                                value: 3,
                                child: Text('3 Rounds'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                updateSubmissionRounds(value);
                              }
                            },
                          )
                        else
                          Text(
                            '$selectedRounds Rounds Selected',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                            ),
                          ),

                        const SizedBox(height: 8),

                        const Text(
                          'Each player must submit one clue word in every round.',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  if (status == 'playing')
                    buildButton(
                      'REVEAL MY ROLE',
                      Icons.visibility,
                          () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RoleRevealScreen(
                              roomCode: code,
                            ),
                          ),
                        );
                      },
                    )
                  else if (isHost)
                    buildButton(
                      'START GAME',
                      Icons.play_arrow,
                      startGame,
                      enabled: playerCount >= 4,
                    )
                  else
                    const Text(
                      'Waiting for the host to start...',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60),
                    ),

                  const SizedBox(height: 15),

                  buildButton(
                    'LEAVE ROOM',
                    Icons.exit_to_app,
                    leaveRoom,
                    color: Colors.redAccent,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // SECTION TITLE
  Widget buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: Color(0xFFB026FF),
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  // ROOM DECORATION
  BoxDecoration roomDecoration() {
    return BoxDecoration(
      color: const Color(0xFF160D22),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(
        color: const Color(0xFF572080),
      ),
    );
  }

  // BUTTON
  Widget buildButton(
      String title,
      IconData icon,
      VoidCallback onPressed, {
        Color color = const Color(0xFF8A2BE2),
        bool enabled = true,
      }) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton.icon(
        onPressed: enabled ? onPressed : null,
        icon: Icon(icon),
        label: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.white12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
