
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'game_lobby_screen.dart';

class GameResultScreen extends StatefulWidget {
  final String roomCode;

  const GameResultScreen({
    super.key,
    required this.roomCode,
  });

  @override
  State<GameResultScreen> createState() =>
      _GameResultScreenState();
}

class _GameResultScreenState extends State<GameResultScreen> {
  final FirebaseFirestore db = FirebaseFirestore.instance;
  final FirebaseAuth auth = FirebaseAuth.instance;

  bool isLoading = false;
  bool hasNavigated = false;

  String get uid => auth.currentUser!.uid;

  DocumentReference get roomRef =>
      db.collection('rooms').doc(widget.roomCode);

  // RETURN ALL PLAYERS TO LOBBY
  void returnToLobby() {
    if (!mounted || hasNavigated) return;

    hasNavigated = true;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => GameLobbyScreen(
          initialRoomCode: widget.roomCode,
        ),
      ),
          (route) => route.isFirst,
    );
  }

  // PLAY AGAIN
  Future<void> playAgain() async {
    if (isLoading) return;

    setState(() => isLoading = true);

    try {
      final roomSnapshot = await roomRef.get();

      if (!roomSnapshot.exists) {
        throw Exception('Room not found.');
      }

      final roomData = roomSnapshot.data() as Map<String, dynamic>;

      if (roomData['hostId'] != uid) {
        throw Exception('Only the host can restart the game.');
      }

      if (roomData['status'] != 'finished') {
        throw Exception('The current game is not finished.');
      }

      // GET OLD GAME DATA
      final votes = await roomRef.collection('votes').get();

      final roles =
      await roomRef.collection('privateRoles').get();

      final submissions =
      await roomRef.collection('wordSubmissions').get();

      // DELETE OLD DATA AND RESET ROOM
      final batch = db.batch();

      for (final vote in votes.docs) {
        batch.delete(vote.reference);
      }

      for (final role in roles.docs) {
        batch.delete(role.reference);
      }

      for (final submission in submissions.docs) {
        batch.delete(submission.reference);
      }

      batch.update(roomRef, {
        'status': 'waiting',

        // RESET SUBMISSION PROGRESS
        'currentSubmissionRound': 1,
        'submissionComplete': false,

        // RESET DISCUSSION TIMER
        'discussionEndsAt': FieldValue.delete(),

        // RESET RESULTS
        'winner': null,
        'impostorName': null,
        'eliminatedPlayerName': null,
        'eliminatedPlayerId': null,
        'isTie': false,
        'highestVotes': 0,
        'finishedAt': FieldValue.delete(),
      });

      await batch.commit();

      if (!mounted) return;

      returnToLobby();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst('Exception: ', ''),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: roomRef.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(
            backgroundColor: Color(0xFF05000D),
            body: Center(
              child: Text(
                'Unable to load game results.',
                style: TextStyle(color: Colors.white),
              ),
            ),
          );
        }

        if (!snapshot.hasData || !snapshot.data!.exists) {
          return const Scaffold(
            backgroundColor: Color(0xFF05000D),
            body: Center(
              child: CircularProgressIndicator(
                color: Color(0xFFB026FF),
              ),
            ),
          );
        }

        final data =
        snapshot.data!.data() as Map<String, dynamic>;

        // OTHER PLAYERS AUTOMATICALLY RETURN TO LOBBY
        if (data['status'] == 'waiting') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            returnToLobby();
          });

          return const Scaffold(
            backgroundColor: Color(0xFF05000D),
            body: Center(
              child: CircularProgressIndicator(
                color: Color(0xFFB026FF),
              ),
            ),
          );
        }

        if (data['status'] != 'finished') {
          return const Scaffold(
            backgroundColor: Color(0xFF05000D),
            body: Center(
              child: Text(
                'Waiting for the game result...',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          );
        }

        final winner = data['winner'] ?? 'Unknown';
        final impostorName = data['impostorName'] ?? 'Unknown';

        final eliminatedName =
            data['eliminatedPlayerName'] ?? 'Unknown';

        final isTie = data['isTie'] == true;
        final highestVotes = data['highestVotes'] ?? 0;

        final playersWon = winner == 'Players';
        final isHost = data['hostId'] == uid;

        return Scaffold(
          backgroundColor: const Color(0xFF05000D),

          appBar: AppBar(
            automaticallyImplyLeading: false,
            backgroundColor: const Color(0xFF100020),
            title: const Text(
              'GAME RESULTS',
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(25),
              child: Column(
                children: [
                  Icon(
                    playersWon
                        ? Icons.emoji_events
                        : Icons.masks,
                    color: const Color(0xFFB026FF),
                    size: 85,
                  ),

                  const SizedBox(height: 25),

                  Text(
                    playersWon
                        ? 'PLAYERS WIN!'
                        : 'IMPOSTOR WINS!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: playersWon
                          ? Colors.greenAccent
                          : Colors.redAccent,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 30),

                  resultCard(
                    'THE IMPOSTOR',
                    impostorName.toString(),
                  ),

                  const SizedBox(height: 15),

                  resultCard(
                    'VOTING RESULT',
                    isTie
                        ? 'TIE - No player eliminated'
                        : '$eliminatedName was eliminated',
                  ),

                  const SizedBox(height: 15),

                  resultCard(
                    'HIGHEST VOTES',
                    highestVotes.toString(),
                  ),

                  const SizedBox(height: 30),

                  const Text(
                    'Thanks for playing Find the Impostor!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),

                  const SizedBox(height: 30),

                  if (isHost)
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: isLoading ? null : playAgain,
                        icon: const Icon(Icons.replay),
                        label: Text(
                          isLoading
                              ? 'RESETTING GAME...'
                              : 'PLAY AGAIN',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF8A2BE2),
                          foregroundColor: Colors.white,
                        ),
                      ),
                    )
                  else
                    const Text(
                      'Waiting for the host to start another round...',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    ),

                  const SizedBox(height: 15),

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.popUntil(
                          context,
                              (route) => route.isFirst,
                        );
                      },
                      icon: const Icon(Icons.home),
                      label: const Text('BACK TO HOME'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF572080),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // RESULT CARD
  Widget resultCard(String title, String value) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF160D22),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: const Color(0xFF572080),
        ),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 13,
            ),
          ),

          const SizedBox(height: 10),

          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFFB026FF),
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
