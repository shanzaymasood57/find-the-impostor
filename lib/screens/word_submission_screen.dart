
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'discussion_screen.dart';

class WordSubmissionScreen extends StatefulWidget {
  final String roomCode;

  const WordSubmissionScreen({
    super.key,
    required this.roomCode,
  });

  @override
  State<WordSubmissionScreen> createState() =>
      _WordSubmissionScreenState();
}

class _WordSubmissionScreenState
    extends State<WordSubmissionScreen> {
  final TextEditingController wordController =
  TextEditingController();

  final FirebaseFirestore db = FirebaseFirestore.instance;
  final String uid = FirebaseAuth.instance.currentUser!.uid;

  bool isSubmitting = false;
  bool isAdvancingRound = false;
  bool hasNavigated = false;

  DocumentReference<Map<String, dynamic>> get roomRef =>
      db.collection('rooms').doc(widget.roomCode);

  CollectionReference<Map<String, dynamic>> get playersRef =>
      roomRef.collection('players');

  CollectionReference<Map<String, dynamic>> get submissionsRef =>
      roomRef.collection('wordSubmissions');

  String submissionId(int round) => 'round_${round}_$uid';

  // SUBMIT WORD FOR CURRENT ROUND
  Future<void> submitWord(int currentRound) async {
    final word = wordController.text.trim();

    if (word.isEmpty) {
      showMessage('Please enter a clue word.');
      return;
    }

    if (word.length > 30) {
      showMessage('Word must be 30 characters or less.');
      return;
    }

    if (word.contains('\n')) {
      showMessage('Please enter only one clue word.');
      return;
    }

    setState(() {
      isSubmitting = true;
    });

    try {
      final playerRef = playersRef.doc(uid);
      final submissionRef =
      submissionsRef.doc(submissionId(currentRound));

      await db.runTransaction((transaction) async {
        final roomSnapshot = await transaction.get(roomRef);
        final playerSnapshot = await transaction.get(playerRef);
        final existingSubmission =
        await transaction.get(submissionRef);

        if (!roomSnapshot.exists) {
          throw Exception('Room does not exist.');
        }

        if (!playerSnapshot.exists) {
          throw Exception('You are not a member of this room.');
        }

        final roomData = roomSnapshot.data()!;

        final savedRound =
            roomData['currentSubmissionRound'] as int? ?? 1;

        final totalRounds =
            roomData['submissionRounds'] as int? ?? 3;

        if (roomData['status'] != 'playing') {
          throw Exception('The game is not active.');
        }

        if (roomData['submissionComplete'] == true) {
          throw Exception('All submission rounds are complete.');
        }

        if (savedRound != currentRound ||
            savedRound > totalRounds) {
          throw Exception('This submission round has ended.');
        }

        if (existingSubmission.exists) {
          throw Exception(
            'You have already submitted in this round.',
          );
        }

        final username =
            playerSnapshot.data()?['username'] ?? 'Player';

        transaction.set(submissionRef, {
          'uid': uid,
          'username': username,
          'submittedWord': word,
          'round': currentRound,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      wordController.clear();

      if (mounted) {
        showMessage('Your clue has been submitted!');
      }
    } catch (e) {
      if (mounted) {
        showMessage(
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isSubmitting = false;
        });
      }
    }
  }

  // HOST ADVANCES TO THE NEXT ROUND
  Future<void> advanceRound(int currentRound) async {
    if (isAdvancingRound || hasNavigated || !mounted) {
      return;
    }

    isAdvancingRound = true;

    try {
      final roomSnapshot = await roomRef.get();

      if (!roomSnapshot.exists) return;

      final roomData = roomSnapshot.data()!;

      if (roomData['hostId'] != uid ||
          roomData['status'] != 'playing' ||
          roomData['submissionComplete'] == true) {
        return;
      }

      final savedRound =
          roomData['currentSubmissionRound'] as int? ?? 1;

      final totalRounds =
          roomData['submissionRounds'] as int? ?? 3;

      if (savedRound != currentRound) return;

      final playersSnapshot = await playersRef.get();

      final submissionsSnapshot = await submissionsRef
          .where('round', isEqualTo: currentRound)
          .get();

      if (playersSnapshot.docs.isEmpty) return;

      final submittedUids = submissionsSnapshot.docs
          .map((doc) => doc.data()['uid'] as String?)
          .whereType<String>()
          .toSet();

      final allPlayersSubmitted = playersSnapshot.docs.every(
            (player) => submittedUids.contains(player.id),
      );

      if (!allPlayersSubmitted) return;

      // Check again before updating the room.
      await db.runTransaction((transaction) async {
        final latestRoom = await transaction.get(roomRef);

        if (!latestRoom.exists) return;

        final latestData = latestRoom.data()!;

        final latestRound =
            latestData['currentSubmissionRound'] as int? ?? 1;

        if (latestData['hostId'] != uid ||
            latestData['status'] != 'playing' ||
            latestData['submissionComplete'] == true ||
            latestRound != currentRound) {
          return;
        }

        if (currentRound < totalRounds) {
          transaction.update(roomRef, {
            'currentSubmissionRound': currentRound + 1,
          });
        } else {
          transaction.update(roomRef, {
            'submissionComplete': true,
          });
        }
      });
    } catch (e) {
      debugPrint('Round advancement error: $e');
    } finally {
      isAdvancingRound = false;
    }
  }

  // NAVIGATE TO DISCUSSION
  void goToDiscussion() {
    if (hasNavigated || !mounted) return;

    hasNavigated = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => DiscussionScreen(
            roomCode: widget.roomCode,
          ),
        ),
      );
    });
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    wordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05000D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF100020),
        title: const Text('SUBMIT YOUR WORD'),
        automaticallyImplyLeading: false,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: roomRef.snapshots(),
        builder: (context, roomSnapshot) {
          if (!roomSnapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(
                color: Color(0xFFB026FF),
              ),
            );
          }

          if (!roomSnapshot.data!.exists) {
            return const Center(
              child: Text(
                'Room not found.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          final roomData = roomSnapshot.data!.data()!;

          final currentRound =
              roomData['currentSubmissionRound'] as int? ?? 1;

          final totalRounds =
              roomData['submissionRounds'] as int? ?? 3;

          final isComplete =
              roomData['submissionComplete'] == true;

          final gameStatus =
              roomData['status'] as String? ?? 'waiting';

          if (gameStatus == 'finished') {
            return const Center(
              child: Text(
                'Game has finished.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          if (gameStatus != 'playing') {
            return const Center(
              child: Text(
                'Waiting for the game to start...',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          if (isComplete || currentRound > totalRounds) {
            goToDiscussion();

            return const Center(
              child: CircularProgressIndicator(
                color: Color(0xFFB026FF),
              ),
            );
          }

          return StreamBuilder<
              QuerySnapshot<Map<String, dynamic>>>(
            stream: playersRef.snapshots(),
            builder: (context, playerSnapshot) {
              if (!playerSnapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFFB026FF),
                  ),
                );
              }

              final players = playerSnapshot.data!.docs;

              return StreamBuilder<
                  QuerySnapshot<Map<String, dynamic>>>(
                stream: submissionsRef
                    .where(
                  'round',
                  isEqualTo: currentRound,
                )
                    .snapshots(),
                builder: (context, submissionSnapshot) {
                  if (!submissionSnapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFFB026FF),
                      ),
                    );
                  }

                  final submissions =
                      submissionSnapshot.data!.docs;

                  final submittedUids = submissions
                      .map((doc) => doc.data()['uid'] as String?)
                      .whereType<String>()
                      .toSet();

                  final alreadySubmitted =
                  submittedUids.contains(uid);

                  final allSubmitted = players.isNotEmpty &&
                      players.every(
                            (player) =>
                            submittedUids.contains(player.id),
                      );

                  // Only the host advances the round.
                  if (allSubmitted &&
                      roomData['hostId'] == uid) {
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) {
                      advanceRound(currentRound);
                    });
                  }

                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 15),

                        const Icon(
                          Icons.edit_note,
                          size: 75,
                          color: Color(0xFFB026FF),
                        ),

                        const SizedBox(height: 18),

                        Text(
                          'ROUND $currentRound OF $totalRounds',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFB026FF),
                            fontSize: 25,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 15),

                        const Text(
                          'YOUR CLUE WORD',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 12),

                        const Text(
                          'Think of one word associated with your secret word. Do not reveal your actual secret word!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                          ),
                        ),

                        const SizedBox(height: 25),

                        if (!alreadySubmitted)
                          TextField(
                            controller: wordController,
                            maxLength: 30,
                            textCapitalization:
                            TextCapitalization.sentences,
                            style: const TextStyle(
                              color: Colors.white,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Enter your clue word',
                              hintStyle: const TextStyle(
                                color: Colors.white54,
                              ),
                              filled: true,
                              fillColor:
                              const Color(0xFF160D22),
                              border: OutlineInputBorder(
                                borderRadius:
                                BorderRadius.circular(15),
                              ),
                              enabledBorder:
                              OutlineInputBorder(
                                borderRadius:
                                BorderRadius.circular(15),
                                borderSide: const BorderSide(
                                  color: Color(0xFF8A2BE2),
                                ),
                              ),
                            ),
                          )
                        else
                          const Text(
                            'Your word has been submitted!',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.greenAccent,
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                        const SizedBox(height: 15),

                        if (!alreadySubmitted)
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => submitWord(currentRound),
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                const Color(0xFF8A2BE2),
                                foregroundColor: Colors.white,
                              ),
                              child: isSubmitting
                                  ? const CircularProgressIndicator(
                                color: Colors.white,
                              )
                                  : const Text(
                                'SUBMIT WORD',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),

                        const SizedBox(height: 30),

                        const Text(
                          'PLAYER SUBMISSIONS',
                          style: TextStyle(
                            color: Color(0xFFB026FF),
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 15),

                        ...players.map((player) {
                          final playerData = player.data();

                          final playerName =
                              playerData['username'] ?? 'Player';

                          final hasSubmitted =
                          submittedUids.contains(player.id);

                          final playerSubmission =
                          submissions.where(
                                (doc) =>
                            doc.data()['uid'] == player.id,
                          );

                          final clueWord = playerSubmission.isEmpty
                              ? null
                              : playerSubmission.first
                              .data()['submittedWord'];

                          return Container(
                            margin: const EdgeInsets.only(
                              bottom: 10,
                            ),
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: const Color(0xFF160D22),
                              borderRadius:
                              BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFF572080),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.person,
                                  color: Color(0xFFB026FF),
                                ),

                                const SizedBox(width: 12),

                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        playerName.toString(),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight:
                                          FontWeight.bold,
                                        ),
                                      ),

                                      if (hasSubmitted)
                                        Text(
                                          clueWord?.toString() ??
                                              'Submitted',
                                          style: const TextStyle(
                                            color:
                                            Colors.greenAccent,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),

                                Text(
                                  hasSubmitted
                                      ? 'Submitted'
                                      : 'Waiting',
                                  style: TextStyle(
                                    color: hasSubmitted
                                        ? Colors.greenAccent
                                        : Colors.orangeAccent,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),

                        const SizedBox(height: 15),

                        Text(
                          '${submittedUids.length} / ${players.length} players submitted',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),

                        const SizedBox(height: 20),

                        Text(
                          allSubmitted
                              ? 'All players submitted. Moving to the next round...'
                              : 'Waiting for everyone to submit...',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white54,
                          ),
                        ),

                        const SizedBox(height: 15),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
