
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'voting_screen.dart';

class DiscussionScreen extends StatefulWidget {
  final String roomCode;

  const DiscussionScreen({
    super.key,
    required this.roomCode,
  });

  @override
  State<DiscussionScreen> createState() =>
      _DiscussionScreenState();
}

class _DiscussionScreenState extends State<DiscussionScreen> {
  final FirebaseFirestore db = FirebaseFirestore.instance;
  final FirebaseAuth auth = FirebaseAuth.instance;

  Timer? countdownTimer;

  bool isStarting = false;
  bool hasNavigated = false;

  String get uid => auth.currentUser!.uid;

  DocumentReference get roomRef =>
      db.collection('rooms').doc(widget.roomCode);

  CollectionReference get submissionsRef =>
      roomRef.collection('wordSubmissions');

  @override
  void initState() {
    super.initState();

    countdownTimer = Timer.periodic(
      const Duration(seconds: 1),
          (_) {
        if (mounted) {
          setState(() {});
        }
      },
    );
  }

  @override
  void dispose() {
    countdownTimer?.cancel();
    super.dispose();
  }

  // HOST INITIALIZES THE SHARED 40-SECOND TIMER
  Future<void> startDiscussionTimer() async {
    if (isStarting) return;

    isStarting = true;

    try {
      await db.runTransaction((transaction) async {
        final snapshot = await transaction.get(roomRef);

        if (!snapshot.exists) return;

        final data = snapshot.data() as Map<String, dynamic>;

        if (data['hostId'] != uid) return;

        if (data['status'] != 'playing') return;

        // Wait until every submission round is complete.
        if (data['submissionComplete'] != true) return;

        // Never restart an existing timer.
        if (data['discussionEndsAt'] != null) return;

        final endTime = Timestamp.fromDate(
          DateTime.now().add(
            const Duration(seconds: 40),
          ),
        );

        transaction.update(roomRef, {
          'discussionEndsAt': endTime,
        });
      });
    } catch (e) {
      debugPrint('Discussion timer error: $e');
    } finally {
      isStarting = false;
    }
  }

  // AUTOMATIC NAVIGATION TO VOTING
  void goToVoting() {
    if (hasNavigated || !mounted) return;

    hasNavigated = true;

    countdownTimer?.cancel();

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => VotingScreen(
          roomCode: widget.roomCode,
        ),
      ),
    );
  }

  // BUILD CLUE WORDS GROUPED BY ROUND
  Widget buildSubmissions(
      List<QueryDocumentSnapshot> documents,
      int totalRounds,
      ) {
    if (documents.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'No clues submitted yet.',
          style: TextStyle(color: Colors.white60),
        ),
      );
    }

    final Map<int, List<Map<String, dynamic>>> grouped = {};

    for (int i = 1; i <= totalRounds; i++) {
      grouped[i] = [];
    }

    for (final document in documents) {
      final data = document.data() as Map<String, dynamic>;

      final round = data['round'] as int? ?? 1;

      grouped.putIfAbsent(round, () => []);

      grouped[round]!.add(data);
    }

    final rounds = grouped.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rounds.map((round) {
        final clues = grouped[round]!;

        return Container(
          margin: const EdgeInsets.only(bottom: 15),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: const Color(0xFF160D22),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: const Color(0xFF572080),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ROUND $round',
                style: const TextStyle(
                  color: Color(0xFFB026FF),
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 12),

              if (clues.isEmpty)
                const Text(
                  'No clues for this round.',
                  style: TextStyle(color: Colors.white54),
                ),

              ...clues.map((clue) {
                final name = clue['username'] ?? 'Player';
                final word = clue['submittedWord'] ?? '';

                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF251332),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.person,
                        color: Color(0xFFB026FF),
                      ),

                      const SizedBox(width: 10),

                      Expanded(
                        child: Text(
                          name.toString(),
                          style: const TextStyle(
                            color: Colors.white70,
                          ),
                        ),
                      ),

                      Text(
                        word.toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05000D),

      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: const Color(0xFF100020),
        title: const Text(
          'DISCUSSION TIME',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
      ),

      body: StreamBuilder<DocumentSnapshot>(
        stream: roomRef.snapshots(),
        builder: (context, roomSnapshot) {
          if (roomSnapshot.hasError) {
            return const Center(
              child: Text(
                'Unable to load discussion.',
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

          final data =
          roomSnapshot.data!.data() as Map<String, dynamic>;

          if (data['status'] == 'finished') {
            return const Center(
              child: Text(
                'Game finished.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          if (data['status'] != 'playing') {
            return const Center(
              child: Text(
                'Waiting for the game...',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          final submissionComplete =
              data['submissionComplete'] == true;

          final totalRounds =
              data['submissionRounds'] as int? ?? 3;

          // Only initialize the timer after all rounds finish.
          if (submissionComplete &&
              data['discussionEndsAt'] == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                startDiscussionTimer();
              }
            });
          }

          if (!submissionComplete) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(25),
                child: Text(
                  'Waiting for all players to complete their word submissions...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                  ),
                ),
              ),
            );
          }

          final endTime =
          data['discussionEndsAt'] as Timestamp?;

          return StreamBuilder<QuerySnapshot>(
            stream: submissionsRef.snapshots(),
            builder: (context, submissionsSnapshot) {
              if (submissionsSnapshot.hasError) {
                return const Center(
                  child: Text(
                    'Unable to load submitted clues.',
                    style: TextStyle(color: Colors.white),
                  ),
                );
              }

              if (!submissionsSnapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFFB026FF),
                  ),
                );
              }

              final documents =
              submissionsSnapshot.data!.docs.toList();

              documents.sort((a, b) {
                final first = a.data() as Map<String, dynamic>;
                final second = b.data() as Map<String, dynamic>;

                final firstRound = first['round'] as int? ?? 1;
                final secondRound = second['round'] as int? ?? 1;

                return firstRound.compareTo(secondRound);
              });

              if (endTime == null) {
                return const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFFB026FF),
                  ),
                );
              }

              final remaining = endTime
                  .toDate()
                  .difference(DateTime.now())
                  .inSeconds;

              final seconds = remaining > 0 ? remaining : 0;

              if (seconds == 0) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  goToVoting();
                });
              }

              final minutesText =
              (seconds ~/ 60).toString().padLeft(2, '0');

              final secondsText =
              (seconds % 60).toString().padLeft(2, '0');

              return SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 10),

                    const Icon(
                      Icons.forum,
                      color: Color(0xFFB026FF),
                      size: 65,
                    ),

                    const SizedBox(height: 15),

                    const Text(
                      'DISCUSS WITH PLAYERS!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 10),

                    const Text(
                      'Review the clues and figure out who the Impostor is. Do not reveal your secret word!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),

                    const SizedBox(height: 25),

                    // SHARED COUNTDOWN
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: const Color(0xFF160D22),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFB026FF),
                          width: 2,
                        ),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'TIME REMAINING',
                            style: TextStyle(
                              color: Colors.white60,
                              letterSpacing: 2,
                            ),
                          ),

                          const SizedBox(height: 12),

                          Text(
                            '$minutesText:$secondsText',
                            style: const TextStyle(
                              color: Color(0xFFB026FF),
                              fontSize: 52,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          const SizedBox(height: 8),

                          Text(
                            seconds == 0
                                ? 'Moving to voting...'
                                : 'Voting starts automatically when time ends.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 25),

                    const Text(
                      'SUBMITTED CLUES',
                      style: TextStyle(
                        color: Color(0xFFB026FF),
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 15),

                    buildSubmissions(
                      documents,
                      totalRounds,
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
