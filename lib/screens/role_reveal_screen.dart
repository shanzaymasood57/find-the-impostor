
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'word_submission_screen.dart';

class RoleRevealScreen extends StatefulWidget {
  final String roomCode;

  const RoleRevealScreen({
    super.key,
    required this.roomCode,
  });

  @override
  State<RoleRevealScreen> createState() => _RoleRevealScreenState();
}

class _RoleRevealScreenState extends State<RoleRevealScreen> {
  bool revealed = false;

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser!.uid;

    final roleStream = FirebaseFirestore.instance
        .collection('rooms')
        .doc(widget.roomCode)
        .collection('privateRoles')
        .doc(uid)
        .snapshots();

    return Scaffold(
      backgroundColor: const Color(0xFF05000D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF100020),
        title: const Text('YOUR SECRET ROLE'),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: roleStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(
                color: Color(0xFFB026FF),
              ),
            );
          }

          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Unable to load your role.',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(
              child: Text(
                'Your role has not been assigned yet.',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          final data =
          snapshot.data!.data() as Map<String, dynamic>;

          final role = data['role'] as String? ?? 'player';
          final secretWord = data['secretWord'] as String?;

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(25),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.visibility,
                    color: Color(0xFFB026FF),
                    size: 75,
                  ),

                  const SizedBox(height: 25),

                  const Text(
                    'FIND THE IMPOSTOR',
                    style: TextStyle(
                      color: Color(0xFFB026FF),
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),

                  const SizedBox(height: 15),

                  const Text(
                    'Keep your phone private. Do not show your role to anyone!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60),
                  ),

                  const SizedBox(height: 45),

                  if (!revealed)
                    ElevatedButton.icon(
                      onPressed: () {
                        setState(() {
                          revealed = true;
                        });
                      },
                      icon: const Icon(Icons.lock_open),
                      label: const Text('REVEAL MY ROLE'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF8A2BE2),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 30,
                          vertical: 18,
                        ),
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(25),
                      decoration: BoxDecoration(
                        color: const Color(0xFF160D22),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFB026FF),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            role == 'impostor'
                                ? 'YOU ARE THE IMPOSTOR!'
                                : 'YOU ARE A PLAYER',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: role == 'impostor'
                                  ? Colors.redAccent
                                  : const Color(0xFFB026FF),
                              fontSize: 23,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          const SizedBox(height: 25),

                          const Text(
                            'YOUR SECRET WORD',
                            style: TextStyle(
                              color: Colors.white60,
                            ),
                          ),

                          const SizedBox(height: 12),

                          Text(
                            secretWord ?? 'Word not assigned',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          const SizedBox(height: 15),

                          Text(
                            role == 'impostor'
                                ? 'You have a different related word.'
                                : 'Remember your word!',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),

                  const SizedBox(height: 35),

                  if (revealed)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => WordSubmissionScreen(
                                roomCode: widget.roomCode,
                              ),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF8A2BE2),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            vertical: 16,
                          ),
                        ),
                        child: const Text('GO TO WORD SUBMISSION'),
                      ),
                    ),

                  const SizedBox(height: 12),

                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF572080),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('BACK TO LOBBY'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
