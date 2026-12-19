
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'game_result_screen.dart';

class VotingScreen extends StatefulWidget {
  final String roomCode;

  const VotingScreen({
    super.key,
    required this.roomCode,
  });

  @override
  State<VotingScreen> createState() => _VotingScreenState();
}

class _VotingScreenState extends State<VotingScreen> {
  final FirebaseFirestore db = FirebaseFirestore.instance;
  final FirebaseAuth auth = FirebaseAuth.instance;

  String? selectedPlayer;

  bool isSubmitting = false;
  bool isCalculating = false;
  bool hasNavigated = false;

  String get uid => auth.currentUser!.uid;

  DocumentReference get roomRef =>
      db.collection('rooms').doc(widget.roomCode);

  CollectionReference get playersRef =>
      roomRef.collection('players');

  CollectionReference get votesRef =>
      roomRef.collection('votes');

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // OPEN RESULTS FOR ALL PLAYERS
  void openResults() {
    if (hasNavigated || !mounted) return;

    hasNavigated = true;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => GameResultScreen(
          roomCode: widget.roomCode,
        ),
      ),
    );
  }

  // SUBMIT VOTE
  Future<void> submitVote(String targetUid) async {
    if (targetUid == uid) {
      showMessage('You cannot vote for yourself.');
      return;
    }

    if (isSubmitting) return;

    setState(() => isSubmitting = true);

    try {
      await db.runTransaction((transaction) async {
        final roomSnapshot = await transaction.get(roomRef);

        if (!roomSnapshot.exists) {
          throw Exception('Room not found.');
        }

        final roomData =
        roomSnapshot.data() as Map<String, dynamic>;

        if (roomData['status'] != 'playing') {
          throw Exception('Voting is not available.');
        }

        final myPlayerRef = playersRef.doc(uid);
        final targetPlayerRef = playersRef.doc(targetUid);
        final myVoteRef = votesRef.doc(uid);

        // READ ALL DOCUMENTS BEFORE WRITING
        final myPlayer =
        await transaction.get(myPlayerRef);

        final targetPlayer =
        await transaction.get(targetPlayerRef);

        final existingVote =
        await transaction.get(myVoteRef);

        if (!myPlayer.exists || !targetPlayer.exists) {
          throw Exception('Invalid player.');
        }

        if (existingVote.exists) {
          throw Exception('You have already voted.');
        }

        transaction.set(myVoteRef, {
          'voterId': uid,
          'targetId': targetUid,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) return;

      setState(() {
        selectedPlayer = null;
      });

      showMessage('Your vote has been submitted!');
    } catch (e) {
      showMessage(
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() => isSubmitting = false);
      }
    }
  }

  // CALCULATE GAME RESULT
  Future<void> calculateResult() async {
    if (isCalculating) return;

    setState(() => isCalculating = true);

    try {
      // GET ROOM
      final roomSnapshot = await roomRef.get();

      if (!roomSnapshot.exists) {
        throw Exception('Room not found.');
      }

      final roomData =
      roomSnapshot.data() as Map<String, dynamic>;

      if (roomData['hostId'] != uid) {
        throw Exception(
          'Only the host can calculate results.',
        );
      }

      if (roomData['status'] != 'playing') {
        throw Exception('Game is not accepting results.');
      }

      // GET PLAYERS AND VOTES
      final playersSnapshot = await playersRef.get();
      final votesSnapshot = await votesRef.get();

      final players = playersSnapshot.docs;
      final votes = votesSnapshot.docs;

      if (players.isEmpty) {
        throw Exception('No players found.');
      }

      if (votes.length != players.length) {
        throw Exception('Not all players have voted.');
      }

      final playerIds = players.map((p) => p.id).toSet();

      // INITIALIZE VOTE COUNTS
      final Map<String, int> voteCounts = {
        for (final player in players) player.id: 0,
      };

      // VALIDATE AND COUNT VOTES
      for (final vote in votes) {
        final voteData =
        vote.data() as Map<String, dynamic>;

        final voterId = voteData['voterId'] as String?;
        final targetId = voteData['targetId'] as String?;

        if (voterId == null ||
            targetId == null ||
            vote.id != voterId ||
            !playerIds.contains(voterId) ||
            !playerIds.contains(targetId) ||
            voterId == targetId) {
          throw Exception('Invalid vote found.');
        }

        voteCounts[targetId] =
            voteCounts[targetId]! + 1;
      }

      // FIND PLAYER WITH MOST VOTES
      final highestVotes = voteCounts.values.reduce(
            (a, b) => a > b ? a : b,
      );

      final topPlayers = voteCounts.entries
          .where((entry) => entry.value == highestVotes)
          .toList();

      final isTie = topPlayers.length > 1;

      String eliminatedName = 'No player';
      String eliminatedId = '';

      if (!isTie) {
        eliminatedId = topPlayers.first.key;

        final eliminatedPlayer =
        players.firstWhere(
              (player) => player.id == eliminatedId,
        );

        final playerData =
        eliminatedPlayer.data() as Map<String, dynamic>;

        eliminatedName =
            playerData['username'] ?? 'Unknown';
      }

      // FIND IMPOSTOR
      final rolesSnapshot =
      await roomRef.collection('privateRoles').get();

      String impostorId = '';
      String impostorName = 'Unknown';

      for (final roleDoc in rolesSnapshot.docs) {
        final roleData = roleDoc.data();

        if (roleData['role'] == 'impostor') {
          impostorId = roleDoc.id;

          final impostorPlayers =
          players.where((p) => p.id == impostorId);

          if (impostorPlayers.isNotEmpty) {
            final playerData =
            impostorPlayers.first.data()
            as Map<String, dynamic>;

            impostorName =
                playerData['username'] ?? 'Unknown';
          }

          break;
        }
      }

      if (impostorId.isEmpty) {
        throw Exception('Impostor role not found.');
      }

      // DETERMINE WINNER
      final winner =
      !isTie && eliminatedId == impostorId
          ? 'Players'
          : 'Impostor';

      // SAVE RESULTS ONLY IF GAME IS STILL PLAYING
      await db.runTransaction((transaction) async {
        final latestRoom =
        await transaction.get(roomRef);

        if (!latestRoom.exists) {
          throw Exception('Room not found.');
        }

        final latestData =
        latestRoom.data() as Map<String, dynamic>;

        if (latestData['hostId'] != uid) {
          throw Exception('Only the host can finish the game.');
        }

        if (latestData['status'] != 'playing') {
          throw Exception('Results have already been calculated.');
        }

        transaction.update(roomRef, {
          'status': 'finished',
          'winner': winner,
          'impostorName': impostorName,
          'eliminatedPlayerName': eliminatedName,
          'eliminatedPlayerId': eliminatedId,
          'isTie': isTie,
          'highestVotes': highestVotes,
          'finishedAt': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) return;

      openResults();
    } catch (e) {
      showMessage(
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() => isCalculating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080011),

      appBar: AppBar(
        title: const Text('VOTE FOR THE IMPOSTOR'),
        backgroundColor: const Color(0xFF160D22),
        automaticallyImplyLeading: false,
      ),

      body: StreamBuilder<QuerySnapshot>(
        stream: playersRef.snapshots(),
        builder: (context, playerSnapshot) {
          if (playerSnapshot.hasError) {
            return const Center(
              child: Text(
                'Unable to load players.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          if (!playerSnapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final players = playerSnapshot.data!.docs;

          return StreamBuilder<DocumentSnapshot>(
            stream: roomRef.snapshots(),
            builder: (context, roomSnapshot) {
              if (!roomSnapshot.hasData ||
                  !roomSnapshot.data!.exists) {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              }

              final roomData =
              roomSnapshot.data!.data()
              as Map<String, dynamic>;

              if (roomData['status'] == 'finished') {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  openResults();
                });

                return const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFFB026FF),
                  ),
                );
              }

              if (roomData['status'] != 'playing') {
                return const Center(
                  child: Text(
                    'Voting is not available.',
                    style: TextStyle(color: Colors.white70),
                  ),
                );
              }

              return StreamBuilder<QuerySnapshot>(
                stream: votesRef.snapshots(),
                builder: (context, voteSnapshot) {
                  if (!voteSnapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  final votes = voteSnapshot.data!.docs;

                  final alreadyVoted =
                  votes.any((vote) => vote.id == uid);

                  final allVoted =
                      players.isNotEmpty &&
                          votes.length == players.length &&
                          votes.every(
                                (vote) => players.any(
                                  (player) => player.id == vote.id,
                            ),
                          );

                  final isHost = roomData['hostId'] == uid;

                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.how_to_vote,
                          size: 65,
                          color: Color(0xFFB026FF),
                        ),

                        const SizedBox(height: 15),

                        const Text(
                          'WHO IS THE IMPOSTOR?',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Text(
                          'Votes: ${votes.length}/${players.length}',
                          style: const TextStyle(
                            color: Color(0xFFB026FF),
                          ),
                        ),

                        const SizedBox(height: 25),

                        if (!alreadyVoted)
                          RadioGroup<String>(
                            groupValue: selectedPlayer,
                            onChanged: (value) {
                              setState(() {
                                selectedPlayer = value;
                              });
                            },
                            child: Column(
                              children: players.map((player) {
                                final playerData =
                                player.data()
                                as Map<String, dynamic>;

                                if (player.id == uid) {
                                  return const SizedBox.shrink();
                                }

                                return Card(
                                  color: const Color(0xFF1B1028),
                                  child: RadioListTile<String>(
                                    value: player.id,
                                    activeColor:
                                    const Color(0xFFB026FF),
                                    title: Text(
                                      playerData['username'] ??
                                          'Player',
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),

                        if (!alreadyVoted)
                          const SizedBox(height: 20),

                        if (!alreadyVoted)
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton(
                              onPressed:
                              selectedPlayer == null ||
                                  isSubmitting
                                  ? null
                                  : () => submitVote(
                                selectedPlayer!,
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                const Color(0xFF8A2BE2),
                              ),
                              child: Text(
                                isSubmitting
                                    ? 'SUBMITTING...'
                                    : 'SUBMIT VOTE',
                                style: const TextStyle(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),

                        if (alreadyVoted && !allVoted)
                          const Text(
                            'Your vote is recorded. Waiting for other players...',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white70,
                            ),
                          ),

                        if (allVoted && isHost)
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton(
                              onPressed: isCalculating
                                  ? null
                                  : calculateResult,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                              ),
                              child: Text(
                                isCalculating
                                    ? 'CALCULATING...'
                                    : 'CALCULATE RESULT',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),

                        if (allVoted && !isHost)
                          const Text(
                            'Everyone has voted! Waiting for the host to calculate the result.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white70,
                            ),
                          ),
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
