
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'game_lobby_screen.dart';
import 'auth_screen.dart';

class HomeScreen extends StatefulWidget {
  final Map<String, Object?> user;

  const HomeScreen({
    super.key,
    required this.user,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, Object?>> users = [];
  bool isLoading = true;

  final FirebaseFirestore db = FirebaseFirestore.instance;
  final FirebaseAuth auth = FirebaseAuth.instance;

  @override
  void initState() {
    super.initState();
    loadUsers();
  }

  // READ: Load users from Firestore
  Future<void> loadUsers() async {
    try {
      final result = await db.collection('users').get();

      if (!mounted) return;

      setState(() {
        users = result.docs.map((doc) {
          return {
            'id': doc.id,
            'username': doc.data()['username'] ?? 'Player',
            'email': doc.data()['email'] ?? '',
          };
        }).toList();

        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isLoading = false;
      });

      showMessage('Unable to load players: $e');
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // UPDATE: Edit player username
  Future<void> editUser(Map<String, Object?> user) async {
    final controller = TextEditingController(
      text: user['username'].toString(),
    );

    final formKey = GlobalKey<FormState>();

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF160D22),
          title: const Text(
            'Edit Player',
            style: TextStyle(color: Colors.white),
          ),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Username',
              ),
              validator: (value) {
                if (value == null || value.trim().length < 3) {
                  return 'Enter at least 3 characters';
                }
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Save Changes'),
            ),
          ],
        );
      },
    );

    if (save == true) {
      try {
        await db.collection('users').doc(user['id'].toString()).update({
          'username': controller.text.trim(),
        });

        await loadUsers();

        if (!mounted) return;

        showMessage('Player updated successfully!');
      } catch (e) {
        if (!mounted) return;
        showMessage('Update failed: $e');
      }
    }

    controller.dispose();
  }

  // DELETE: Delete player profile
  Future<void> deleteUser(Map<String, Object?> user) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF160D22),
          title: const Text(
            'Delete Player?',
            style: TextStyle(color: Colors.white),
          ),
          content: Text(
            'Are you sure you want to delete ${user['username']}?',
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text(
                'Delete',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      final currentUid = auth.currentUser?.uid;
      final selectedUid = user['id'].toString();

      // Delete current user's account document
      if (selectedUid == currentUid) {
        await db.collection('users').doc(selectedUid).delete();
        await auth.signOut();

        if (!mounted) return;

        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => const AuthScreen(),
          ),
              (route) => false,
        );

        return;
      }

      await db.collection('users').doc(selectedUid).delete();

      await loadUsers();

      if (!mounted) return;

      showMessage('Player profile deleted successfully!');
    } catch (e) {
      if (!mounted) return;
      showMessage('Delete failed: $e');
    }
  }

  // LOGOUT
  Future<void> logout() async {
    await auth.signOut();

    if (!mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => const AuthScreen(),
      ),
          (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUsername =
        auth.currentUser?.displayName ??
            widget.user['username']?.toString() ??
            'PLAYER';

    return Scaffold(
      backgroundColor: const Color(0xFF05000D),

      appBar: AppBar(
        backgroundColor: const Color(0xFF100020),
        title: const Text(
          'FIND THE IMPOSTOR',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
          ),
        ),
        actions: [
          IconButton(
            onPressed: logout,
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
          ),
        ],
      ),

      body: isLoading
          ? const Center(
        child: CircularProgressIndicator(
          color: Color(0xFFB026FF),
        ),
      )
          : SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 15),

            Text(
              'WELCOME, ${currentUsername.toUpperCase()}!',
              style: const TextStyle(
                color: Color(0xFFB026FF),
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 8),

            const Text(
              'The mystery begins now. Trust no one!',
              style: TextStyle(color: Colors.white60),
            ),

            const SizedBox(height: 30),

            // PLAY GAME
            buildMenuCard(
              icon: Icons.sports_esports,
              title: 'PLAY GAME',
              subtitle: 'Enter the mystery',
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const GameLobbyScreen(),
                  ),
                );
              },
            ),

            const SizedBox(height: 15),

            // MY PROFILE
            buildMenuCard(
              icon: Icons.person,
              title: 'MY PROFILE',
              subtitle: 'View and edit your account',
              onTap: () {
                final uid = auth.currentUser?.uid;

                final currentUser = users.firstWhere(
                      (u) => u['id'] == uid,
                  orElse: () => widget.user,
                );

                editUser(currentUser);
              },
            ),

            const SizedBox(height: 15),

            // MANAGE PLAYERS
            buildMenuCard(
              icon: Icons.people,
              title: 'MANAGE PLAYERS',
              subtitle: 'View, update and delete profiles',
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlayersScreen(
                      users: users,
                      onRefresh: loadUsers,
                      onEdit: editUser,
                      onDelete: deleteUser,
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 30),

            const Text(
              'YOUR GAME PROFILE',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 15),

            Row(
              children: [
                Expanded(
                  child: statCard(
                    'REGISTERED PLAYERS',
                    users.length.toString(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: statCard(
                    'YOUR ACCOUNT',
                    'ACTIVE',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget buildMenuCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      color: const Color(0xFF160D22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: const BorderSide(
          color: Color(0xFF572080),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.all(15),
        leading: Icon(
          icon,
          color: const Color(0xFFB026FF),
          size: 35,
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Colors.white54),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios,
          color: Color(0xFFB026FF),
          size: 18,
        ),
        onTap: onTap,
      ),
    );
  }

  Widget statCard(String title, String value) {
    return Container(
      padding: const EdgeInsets.all(18),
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
            value,
            style: const TextStyle(
              color: Color(0xFFB026FF),
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

// REGISTERED PLAYERS SCREEN
class PlayersScreen extends StatefulWidget {
  final List<Map<String, Object?>> users;
  final Future<void> Function() onRefresh;
  final Future<void> Function(Map<String, Object?>) onEdit;
  final Future<void> Function(Map<String, Object?>) onDelete;

  const PlayersScreen({
    super.key,
    required this.users,
    required this.onRefresh,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<PlayersScreen> createState() => _PlayersScreenState();
}

class _PlayersScreenState extends State<PlayersScreen> {
  Future<List<Map<String, Object?>>> getPlayers() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .get();

    return snapshot.docs.map((doc) {
      return {
        'id': doc.id,
        'username': doc.data()['username'] ?? 'Player',
        'email': doc.data()['email'] ?? '',
      };
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05000D),

      appBar: AppBar(
        backgroundColor: const Color(0xFF100020),
        title: const Text('REGISTERED PLAYERS'),
      ),

      body: FutureBuilder<List<Map<String, Object?>>>(
        future: getPlayers(),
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
                'Unable to load players.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }

          final users = snapshot.data ?? [];

          if (users.isEmpty) {
            return const Center(
              child: Text(
                'No registered players found.',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(15),
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index];

              return Card(
                color: const Color(0xFF160D22),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF572080),
                    child: Icon(
                      Icons.person,
                      color: Colors.white,
                    ),
                  ),

                  title: Text(
                    user['username'].toString(),
                    style: const TextStyle(color: Colors.white),
                  ),

                  subtitle: Text(
                    user['email'].toString(),
                    style: const TextStyle(color: Colors.white54),
                  ),

                  trailing: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_vert,
                      color: Colors.white,
                    ),
                    onSelected: (value) async {
                      if (value == 'edit') {
                        await widget.onEdit(user);
                      } else if (value == 'delete') {
                        await widget.onDelete(user);
                      }

                      if (mounted) {
                        setState(() {});
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('Edit'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete'),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
