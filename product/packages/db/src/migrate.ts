import {migrate,pool} from './index.js';await migrate();await pool.end();console.log('Database migrations complete');
