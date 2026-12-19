
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:bcrypt/bcrypt.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();

  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    _database = await _initDB();
    return _database!;
  }

  // CREATE DATABASE AND TABLE
  Future<Database> _initDB() async {
    String databasePath = await getDatabasesPath();
    String path = p.join(databasePath, 'find_impostor.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            username TEXT NOT NULL,
            email TEXT NOT NULL UNIQUE,
            password_hash TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
      },
    );
  }

  // CREATE: REGISTER A NEW USER
  Future<int> registerUser({
    required String username,
    required String email,
    required String password,
  }) async {
    final db = await database;

    String hashedPassword = BCrypt.hashpw(
      password,
      BCrypt.gensalt(),
    );

    return await db.insert(
      'users',
      {
        'username': username.trim(),
        'email': email.trim().toLowerCase(),
        'password_hash': hashedPassword,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  // READ: GET ALL USERS (WITHOUT PASSWORD HASHES)
  Future<List<Map<String, Object?>>> getAllUsers() async {
    final db = await database;

    return await db.query(
      'users',
      columns: ['id', 'username', 'email', 'created_at'],
      orderBy: 'id DESC',
    );
  }

  // READ: GET ONE USER BY ID
  Future<Map<String, Object?>?> getUserById(int id) async {
    final db = await database;

    final result = await db.query(
      'users',
      columns: ['id', 'username', 'email', 'created_at'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (result.isEmpty) {
      return null;
    }

    return result.first;
  }

  // READ: LOGIN USER
  Future<Map<String, Object?>?> loginUser({
    required String email,
    required String password,
  }) async {
    final db = await database;

    final result = await db.query(
      'users',
      where: 'email = ?',
      whereArgs: [email.trim().toLowerCase()],
      limit: 1,
    );

    if (result.isEmpty) {
      return null;
    }

    String savedHash = result.first['password_hash'] as String;

    bool passwordMatches = BCrypt.checkpw(
      password,
      savedHash,
    );

    if (!passwordMatches) {
      return null;
    }

    return {
      'id': result.first['id'],
      'username': result.first['username'],
      'email': result.first['email'],
      'created_at': result.first['created_at'],
    };
  }

  // UPDATE: EDIT USERNAME AND EMAIL
  Future<int> updateUser({
    required int id,
    required String username,
    required String email,
  }) async {
    final db = await database;

    return await db.update(
      'users',
      {
        'username': username.trim(),
        'email': email.trim().toLowerCase(),
      },
      where: 'id = ?',
      whereArgs: [id],
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  // UPDATE: CHANGE PASSWORD
  Future<bool> changePassword({
    required int userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final db = await database;

    final result = await db.query(
      'users',
      columns: ['password_hash'],
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );

    if (result.isEmpty) {
      return false;
    }

    String savedHash = result.first['password_hash'] as String;

    if (!BCrypt.checkpw(currentPassword, savedHash)) {
      return false;
    }

    String newHash = BCrypt.hashpw(
      newPassword,
      BCrypt.gensalt(),
    );

    await db.update(
      'users',
      {'password_hash': newHash},
      where: 'id = ?',
      whereArgs: [userId],
    );

    return true;
  }

  // DELETE: DELETE USER ACCOUNT
  Future<int> deleteUser(int id) async {
    final db = await database;

    return await db.delete(
      'users',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // CLOSE DATABASE
  Future<void> closeDatabase() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}