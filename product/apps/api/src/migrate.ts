import {migrate,pool} from '@zhixu/db';
try{await migrate();console.log('Database migration complete');}finally{await pool.end();}
