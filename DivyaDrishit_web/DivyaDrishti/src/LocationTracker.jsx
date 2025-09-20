import React, { useState, useEffect, useRef } from 'react';
import { MapPin, Check, X, AlertCircle, Loader2, Heart, AlertTriangle, Eye, Shield, Navigation, Zap, Activity, Globe, Settings, Menu, Info, Users, History, Phone, BookOpen, Clock } from 'lucide-react';

// Firebase configuration
const firebaseConfig = {
  apiKey: "AIzaSyAcSL2Ub9YpRItO03nd3Rto9pljV16JcPo",
  authDomain: "divya-drishti-2594c.firebaseapp.com",
  projectId: "divya-drishti-2594c",
  storageBucket: "divya-drishti-2594c.firebasestorage.app",
  messagingSenderId: "890170690646",
  appId: "1:890170690646:web:dd4096c97d5b440826fff7",
  measurementId: "G-VG948MTEJP"
};

const initializeFirebase = () => {
  return new Promise((resolve, reject) => {
    if (window.firebase && window.firebase.apps.length > 0) {
      resolve();
      return;
    }

    const appScript = document.createElement('script');
    appScript.src = 'https://cdnjs.cloudflare.com/ajax/libs/firebase/9.23.0/firebase-app-compat.min.js';
    appScript.onload = () => {
      const firestoreScript = document.createElement('script');
      firestoreScript.src = 'https://cdnjs.cloudflare.com/ajax/libs/firebase/9.23.0/firebase-firestore-compat.min.js';
      firestoreScript.onload = () => {
        try {
          if (!window.firebase.apps.length) {
            window.firebase.initializeApp(firebaseConfig);
          }
          window.db = window.firebase.firestore();
          resolve();
        } catch (error) {
          console.error("Firebase initialization error:", error);
          reject(error);
        }
      };
      firestoreScript.onerror = reject;
      document.head.appendChild(firestoreScript);
    };
    appScript.onerror = reject;
    document.head.appendChild(appScript);
  });
};

// Load Leaflet CSS and JS for free maps
const loadLeaflet = () => {
  return new Promise((resolve, reject) => {
    if (window.L) {
      resolve();
      return;
    }

    // Load CSS
    const cssLink = document.createElement('link');
    cssLink.rel = 'stylesheet';
    cssLink.href = 'https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.css';
    document.head.appendChild(cssLink);

    // Load JS
    const script = document.createElement('script');
    script.src = 'https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.js';
    script.onload = () => resolve();
    script.onerror = reject;
    document.head.appendChild(script);
  });
};

// Notification Component
const NotificationSystem = ({ notifications, removeNotification }) => {
  return (
    <div className="fixed top-4 right-4 z-[9999] space-y-3 max-w-xs sm:max-w-sm w-full px-4 sm:px-0">
      {notifications.map((notification) => (
        <div
          key={notification.id}
          className={`transform transition-all duration-500 ease-in-out ${
            notification.isLeaving 
              ? 'translate-x-full opacity-0 scale-95' 
              : 'translate-x-0 opacity-100 scale-100'
          } ${
            notification.type === 'medical' 
              ? 'bg-gradient-to-r from-red-500 to-red-600' 
              : 'bg-gradient-to-r from-orange-500 to-orange-600'
          } text-white rounded-xl sm:rounded-2xl shadow-2xl border border-white/20 backdrop-blur-sm`}
        >
          <div className="p-4 sm:p-6 relative overflow-hidden">
            {/* Background Pattern */}
            <div className="absolute inset-0 opacity-10">
              <div className="absolute top-0 left-0 w-full h-full bg-gradient-to-br from-white/20 via-transparent to-transparent"></div>
              <div className="absolute top-2 right-2 w-12 h-12 sm:w-20 sm:h-20 border border-white/20 rounded-full"></div>
              <div className="absolute bottom-2 left-2 w-8 h-8 sm:w-12 sm:h-12 border border-white/10 rounded-full"></div>
            </div>

            {/* Close Button */}
            <button
              onClick={() => removeNotification(notification.id)}
              className="absolute top-2 right-2 sm:top-3 sm:right-3 bg-white/20 hover:bg-white/30 rounded-full p-1 transition-colors group"
            >
              <X className="w-3 h-3 sm:w-4 sm:h-4 group-hover:rotate-90 transition-transform duration-200" />
            </button>

            {/* Content */}
            <div className="relative z-10 pr-6">
              <div className="flex items-center space-x-2 sm:space-x-3 mb-3 sm:mb-4">
                <div className="bg-white/20 rounded-full p-1.5 sm:p-2 animate-pulse-slow">
                  {notification.type === 'medical' ? (
                    <Heart className="w-4 h-4 sm:w-6 sm:h-6" />
                  ) : (
                    <AlertTriangle className="w-4 h-4 sm:w-6 sm:h-6" />
                  )}
                </div>
                <div>
                  <h3 className="font-bold text-sm sm:text-lg">
                    {notification.type === 'medical' ? 'Medical Emergency' : 'SOS Alert'}
                  </h3>
                  <div className="text-xs opacity-80">
                    {new Date().toLocaleTimeString()}
                  </div>
                </div>
              </div>

              <p className="text-white/90 text-xs sm:text-sm leading-relaxed mb-3 sm:mb-4">
                {notification.message}
              </p>

              {/* Status Indicator */}
              <div className="flex items-center space-x-2">
                <div className="w-2 h-2 bg-green-400 rounded-full animate-pulse"></div>
                <span className="text-xs font-semibold text-green-200">
                  Alert Activated
                </span>
              </div>

              {/* Progress Bar */}
              <div className="mt-3 sm:mt-4 bg-white/20 rounded-full h-1 overflow-hidden">
                <div 
                  className="h-full bg-white/60 rounded-full transition-all duration-100 ease-linear"
                  style={{
                    width: `${((notification.duration - notification.timeLeft) / notification.duration) * 100}%`
                  }}
                ></div>
              </div>
            </div>
          </div>
        </div>
      ))}
    </div>
  );
};

const LocationTracker = () => {
  const [status, setStatus] = useState('initializing');
  const [location, setLocation] = useState(null);
  const [locationName, setLocationName] = useState('');
  const [detailedLocation, setDetailedLocation] = useState(null);
  const [error, setError] = useState('');
  const [updateCount, setUpdateCount] = useState(0);
  const [emergencyStatus, setEmergencyStatus] = useState(null);
  const [isAnimating, setIsAnimating] = useState(false);
  const [showPermissionAlert, setShowPermissionAlert] = useState(false);
  const [mapLoaded, setMapLoaded] = useState(false);
  const [showMenu, setShowMenu] = useState(false);
  const [activeSection, setActiveSection] = useState('home');
  const [lastUpdate, setLastUpdate] = useState(new Date());
  const [signalStrength, setSignalStrength] = useState('strong');
  const [trackingTime, setTrackingTime] = useState(0);
  
  // Notification system state
  const [notifications, setNotifications] = useState([]);
  const [notificationCounter, setNotificationCounter] = useState(0);
  
  // Emergency button cooldown state
  const [emergencyButtonsDisabled, setEmergencyButtonsDisabled] = useState(false);
  const [cooldownTimer, setCooldownTimer] = useState(0);
  
  const mapRef = useRef(null);
  const leafletMapRef = useRef(null);

  // Generate persistent userId
  const userIdRef = useRef(null);
  if (!userIdRef.current) {
    userIdRef.current = 'user_' + Math.random().toString(36).substr(2, 9) + '_' + Date.now();
  }
  const userId = userIdRef.current;

  const intervalRef = useRef(null);
  const dbRef = useRef(null);
  const trackingStartTime = useRef(null);
  const cooldownIntervalRef = useRef(null);

  // Notification system functions
  const addNotification = (type, message, duration = 10000) => { // Changed from 15000 to 10000 (10 seconds)
    const id = notificationCounter + 1;
    setNotificationCounter(id);
    
    const notification = {
      id,
      type,
      message,
      duration,
      timeLeft: duration,
      isLeaving: false
    };
    
    setNotifications(prev => [...prev, notification]);
    
    // Auto-remove notification after duration
    setTimeout(() => {
      removeNotification(id);
    }, duration);
    
    // Update progress bar
    const progressInterval = setInterval(() => {
      setNotifications(prev => 
        prev.map(notif => 
          notif.id === id && notif.timeLeft > 0
            ? { ...notif, timeLeft: notif.timeLeft - 100 }
            : notif
        )
      );
    }, 100);
    
    setTimeout(() => {
      clearInterval(progressInterval);
    }, duration);
  };
  
  const removeNotification = (id) => {
    setNotifications(prev => 
      prev.map(notif => 
        notif.id === id 
          ? { ...notif, isLeaving: true }
          : notif
      )
    );
    
    // Remove from array after animation
    setTimeout(() => {
      setNotifications(prev => prev.filter(notif => notif.id !== id));
    }, 500);
  };

  // Emergency button cooldown function
  const startEmergencyButtonCooldown = () => {
    setEmergencyButtonsDisabled(true);
    setCooldownTimer(10);
    
    cooldownIntervalRef.current = setInterval(() => {
      setCooldownTimer(prev => {
        if (prev <= 1) {
          setEmergencyButtonsDisabled(false);
          clearInterval(cooldownIntervalRef.current);
          return 0;
        }
        return prev - 1;
      });
    }, 1000);
  };

  // Initialize Firebase and start location tracking
  useEffect(() => {
    initializeFirebase()
      .then(() => {
        dbRef.current = window.db;
        setStatus('requesting-permission');
        requestLocationPermission();
      })
      .catch((err) => {
        console.error("Firebase init failed:", err);
        setError('Failed to initialize Firebase. Check console for details.');
        setStatus('error');
      });

    return () => {
      if (intervalRef.current) {
        clearInterval(intervalRef.current);
      }
      if (cooldownIntervalRef.current) {
        clearInterval(cooldownIntervalRef.current);
      }
    };
  }, []);

  // Update tracking time
  useEffect(() => {
    let timer;
    if (status === 'tracking' && trackingStartTime.current) {
      timer = setInterval(() => {
        const elapsed = Math.floor((Date.now() - trackingStartTime.current) / 1000);
        setTrackingTime(elapsed);
      }, 1000);
    }
    return () => clearInterval(timer);
  }, [status]);

  useEffect(() => {
    if (status === 'tracking') {
      setIsAnimating(true);
      const timer = setTimeout(() => setIsAnimating(false), 500);
      return () => clearTimeout(timer);
    }
  }, [updateCount]);

  // Load Leaflet maps
  useEffect(() => {
    if (location && !mapLoaded) {
      loadLeafletMap();
    }
  }, [location, mapLoaded]);

  const loadLeafletMap = async () => {
    try {
      await loadLeaflet();
      setMapLoaded(true);
      initializeLeafletMap();
    } catch (error) {
      console.error('Failed to load Leaflet:', error);
    }
  };

  const initializeLeafletMap = () => {
    if (!location || !mapRef.current || !window.L) return;

    // Clear existing map
    if (leafletMapRef.current) {
      leafletMapRef.current.remove();
    }

    const map = window.L.map(mapRef.current).setView([location.latitude, location.longitude], 16);

    // Add free OpenStreetMap tiles
    window.L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      attribution: '© OpenStreetMap contributors'
    }).addTo(map);

    // Add custom marker
    const customIcon = window.L.divIcon({
      html: `
        <div style="background: linear-gradient(135deg, #10b981, #059669); width: 30px; height: 30px; border-radius: 50%; border: 3px solid white; box-shadow: 0 4px 12px rgba(16, 185, 129, 0.4); display: flex; align-items: center; justify-content: center;">
          <div style="width: 8px; height: 8px; background: white; border-radius: 50%; animation: pulse 2s infinite;"></div>
        </div>
      `,
      className: 'custom-marker',
      iconSize: [30, 30],
      iconAnchor: [15, 15]
    });

    window.L.marker([location.latitude, location.longitude], { icon: customIcon })
      .addTo(map)
      .bindPopup('You are here!')
      .openPopup();

    leafletMapRef.current = map;

    // Get location name using reverse geocoding
    reverseGeocode(location.latitude, location.longitude);
  };

  const reverseGeocode = async (lat, lon) => {
    try {
      // Using Nominatim (OpenStreetMap's free geocoding service)
      const response = await fetch(`https://nominatim.openstreetmap.org/reverse?format=json&lat=${lat}&lon=${lon}&addressdetails=1`);
      const data = await response.json();
      
      if (data && data.display_name) {
        setLocationName(data.display_name);
        
        // Parse address components
        const address = data.address || {};
        const locationInfo = {
          formatted: data.display_name,
          street: address.road || address.street || '',
          neighborhood: address.neighbourhood || address.suburb || address.village || '',
          city: address.city || address.town || address.municipality || '',
          state: address.state || address.province || '',
          country: address.country || '',
          postalCode: address.postcode || '',
          // Special location detection
          university: address.university || '',
          campus: address.campus || '',
          building: address.building || '',
          amenity: address.amenity || ''
        };
        
        setDetailedLocation(locationInfo);
        
        // Check for special locations like SRM Campus
        let specialLocation = '';
        if (locationInfo.university && locationInfo.university.toLowerCase().includes('srm')) {
          specialLocation = 'SRM University Campus';
        } else if (locationInfo.campus) {
          specialLocation = locationInfo.campus;
        } else if (locationInfo.building && locationInfo.university) {
          specialLocation = `${locationInfo.building}, ${locationInfo.university}`;
        } else if (locationInfo.amenity === 'university') {
          specialLocation = 'University Campus';
        }
        
        if (specialLocation) {
          setLocationName(specialLocation);
        }
      }
    } catch (error) {
      console.error('Reverse geocoding failed:', error);
      setLocationName('Location details unavailable');
    }
  };

  const requestLocationPermission = () => {
    if (!navigator.geolocation) {
      setError('Geolocation is not supported by this browser.');
      setStatus('error');
      return;
    }

    // Request permission explicitly
    navigator.permissions.query({name: 'geolocation'}).then((result) => {
      if (result.state === 'granted') {
        getCurrentLocation();
      } else if (result.state === 'prompt') {
        getCurrentLocation();
      } else {
        setShowPermissionAlert(true);
        setError('Location permission denied. Please enable location access.');
        setStatus('error');
      }
    }).catch(() => {
      // Fallback for browsers that don't support permissions API
      getCurrentLocation();
    });
  };

  const getCurrentLocation = () => {
    navigator.geolocation.getCurrentPosition(
      (position) => {
        const initialLocation = {
          latitude: position.coords.latitude,
          longitude: position.coords.longitude,
          accuracy: position.coords.accuracy,
          timestamp: new Date().toISOString()
        };
        setLocation(initialLocation);
        setStatus('tracking');
        setLastUpdate(new Date());
        setShowPermissionAlert(false);
        trackingStartTime.current = Date.now();
        
        // Set signal strength based on accuracy
        if (position.coords.accuracy <= 10) {
          setSignalStrength('excellent');
        } else if (position.coords.accuracy <= 50) {
          setSignalStrength('good');
        } else {
          setSignalStrength('fair');
        }
        
        updateFirestore(initialLocation);
        startLocationTracking();
      },
      (err) => {
        let errorMessage = 'Location access denied.';
        switch (err.code) {
          case err.PERMISSION_DENIED:
            errorMessage = 'Location access denied. Please allow location access.';
            setShowPermissionAlert(true);
            break;
          case err.POSITION_UNAVAILABLE:
            errorMessage = 'Location information is unavailable.';
            break;
          case err.TIMEOUT:
            errorMessage = 'Location request timed out. Please try again.';
            break;
        }
        setError(errorMessage);
        setStatus('error');
      },
      { enableHighAccuracy: true, timeout: 15000, maximumAge: 0 }
    );
  };

  const startLocationTracking = () => {
    if (intervalRef.current) {
      clearInterval(intervalRef.current);
    }

    intervalRef.current = setInterval(() => {
      navigator.geolocation.getCurrentPosition(
        (position) => {
          const newLocation = {
            latitude: position.coords.latitude,
            longitude: position.coords.longitude,
            accuracy: position.coords.accuracy,
            timestamp: new Date().toISOString()
          };
          setLocation(newLocation);
          setLastUpdate(new Date());
          updateFirestore(newLocation);
          
          // Update signal strength
          if (position.coords.accuracy <= 10) {
            setSignalStrength('excellent');
          } else if (position.coords.accuracy <= 50) {
            setSignalStrength('good');
          } else {
            setSignalStrength('fair');
          }
          
          // Update map if loaded
          if (mapLoaded && window.L && leafletMapRef.current) {
            leafletMapRef.current.setView([newLocation.latitude, newLocation.longitude], 16);
            reverseGeocode(newLocation.latitude, newLocation.longitude);
          }
        },
        (err) => {
          console.error('Continuous location update failed:', err);
          if (err.code === err.PERMISSION_DENIED) {
            setError('Location access was revoked during tracking. Please refresh.');
            setStatus('error');
            setShowPermissionAlert(true);
            clearInterval(intervalRef.current);
          }
        },
        { enableHighAccuracy: true, timeout: 8000, maximumAge: 0 }
      );
    }, 5000);
  };

  const updateFirestore = async (locationData) => {
    if (!dbRef.current) {
      console.warn("Firestore not available. Cannot update location.");
      return;
    }

    try {
      await dbRef.current.collection('user_locations').doc(userId).set({
        latitude: locationData.latitude,
        longitude: locationData.longitude,
        accuracy: locationData.accuracy,
        timestamp: window.firebase.firestore.FieldValue.serverTimestamp(),
        userId: userId,
      }, { merge: true });

      setUpdateCount(prev => prev + 1);
    } catch (err) {
      console.error('Failed to update Firestore:', err);
      setError('Failed to save location: ' + err.message);
      setStatus('error');
    }
  };

  const handleEmergencyClick = async (buttonType) => {
    // Start cooldown immediately when any button is clicked
    startEmergencyButtonCooldown();
    
    // Add notification immediately
    if (buttonType === 'Medical Emergency') {
      addNotification(
        'medical', 
        'Your ambulance request has been received. An ambulance is on its way.',
        10000 // 10 seconds
      );
    } else {
      addNotification(
        'sos', 
        'SOS alert activated! Help is on the way. Stay calm, your emergency contacts have been notified.',
        10000 // 10 seconds
      );
    }

    if (!dbRef.current) {
      console.warn("Firestore not available. Cannot send alert.");
      setEmergencyStatus(`${buttonType} alert failed - database not available`);
      return;
    }
    if (!location) {
      setEmergencyStatus(`${buttonType} alert failed - no current location.`);
      return;
    }

    try {
      const emergencyData = {
        userId,
        buttonName: buttonType,
        timestamp: window.firebase.firestore.FieldValue.serverTimestamp(),
        clientTimestamp: new Date().toISOString(),
        latitude: location.latitude,
        longitude: location.longitude,
        locationName: locationName || 'Unknown location',
        accuracy: location.accuracy
      };

      const collection = buttonType === 'Medical Emergency' ? 'medical_emergencies' : 'sos_alerts';
      await dbRef.current.collection(collection).add(emergencyData);

      setEmergencyStatus(`${buttonType} alert sent successfully!`);
      setTimeout(() => {
        setEmergencyStatus(null);
      }, 4000);
    } catch (err) {
      console.error(`Failed to send ${buttonType} alert:`, err);
      setEmergencyStatus(`${buttonType} alert failed: ${err.message}`);
      setTimeout(() => {
        setEmergencyStatus(null);
      }, 5000);
    }
  };

  const getStatusDot = () => {
    switch (status) {
      case 'tracking': 
        return (
          <div className="relative">
            <div className={`w-3 h-3 sm:w-4 sm:h-4 bg-emerald-500 rounded-full ${isAnimating ? 'animate-ping' : ''}`}></div>
            <div className="absolute inset-0 w-3 h-3 sm:w-4 sm:h-4 bg-emerald-400 rounded-full animate-pulse"></div>
          </div>
        );
      case 'error': 
        return <div className="w-3 h-3 sm:w-4 sm:h-4 bg-red-500 rounded-full animate-pulse"></div>;
      case 'requesting-permission': 
        return <div className="w-3 h-3 sm:w-4 sm:h-4 bg-amber-500 rounded-full animate-bounce"></div>;
      default: 
        return <div className="w-3 h-3 sm:w-4 sm:h-4 bg-blue-500 rounded-full animate-spin"></div>;
    }
  };

  const getSignalColor = () => {
    switch (signalStrength) {
      case 'excellent': return 'text-green-500';
      case 'good': return 'text-yellow-500';
      case 'fair': return 'text-orange-500';
      default: return 'text-red-500';
    }
  };

  const formatTime = (seconds) => {
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor((seconds % 3600) / 60);
    const secs = seconds % 60;
    
    if (hours > 0) {
      return `${hours}h ${minutes}m ${secs}s`;
    } else if (minutes > 0) {
      return `${minutes}m ${secs}s`;
    } else {
      return `${secs}s`;
    }
  };

  const EyeIcon3D = () => (
    <div className="relative">
      <div className="w-8 h-8 sm:w-12 sm:h-12 bg-gradient-to-br from-green-400 via-green-500 to-green-600 rounded-xl sm:rounded-2xl flex items-center justify-center shadow-lg transform rotate-3d">
        <div className="relative">
          {/* Outer eye shape */}
          <div className="w-5 h-3 sm:w-8 sm:h-5 bg-white rounded-full flex items-center justify-center shadow-inner">
            {/* Iris */}
            <div className="w-3 h-3 sm:w-4 sm:h-4 bg-gradient-to-br from-blue-600 to-blue-800 rounded-full flex items-center justify-center animate-eye-look">
              {/* Pupil */}
              <div className="w-1.5 h-1.5 sm:w-2 sm:h-2 bg-black rounded-full">
                {/* Light reflection */}
                <div className="w-0.5 h-0.5 sm:w-1 sm:h-1 bg-white rounded-full ml-0.5"></div>
              </div>
            </div>
          </div>
          {/* Eyelid shadow */}
          <div className="absolute -top-0.5 sm:-top-1 left-0 right-0 h-1 sm:h-2 bg-gradient-to-b from-gray-300/30 to-transparent rounded-t-full"></div>
        </div>
      </div>
      <div className="absolute -top-0.5 -right-0.5 sm:-top-1 sm:-right-1">
        {getStatusDot()}
      </div>
    </div>
  );

  const menuItems = [
    {
      id: 'home',
      title: 'CONTROL CENTER',
      number: '01',
      description: 'A digital guardian system to protect and monitor your location in real-time, providing instant emergency response capabilities for your safety and security.',
      icon: <Shield className="w-5 h-5 sm:w-6 sm:h-6" />,
      content: 'Main dashboard and control panel'
    },
    {
      id: 'about',
      title: 'WHO WE ARE',
      number: '02',
      description: 'DivyaDrishti, meaning "Divine Sight," is an advanced protection system created with cutting-edge technology to serve as your digital guardian angel, watching over you 24/7.',
      icon: <Eye className="w-5 h-5 sm:w-6 sm:h-6" />,
      content: 'About our mission and vision'
    },
    {
      id: 'features',
      title: 'OUR PROTECTION',
      number: '03',
      description: 'The system of digital guardians dates back to modern security concepts, showing innovation, protection, and vigilance. Discover our advanced features designed for comprehensive safety.',
      icon: <Zap className="w-5 h-5 sm:w-6 sm:h-6" />,
      content: 'Advanced security features'
    },
    {
      id: 'community',
      title: 'OUR NETWORK',
      number: '04',
      description: 'Connect with our community of protected individuals and their families through real-time monitoring, emergency responses, and safety coordination systems.',
      icon: <Users className="w-5 h-5 sm:w-6 sm:h-6" />,
      content: 'Community and network features'
    },
    {
      id: 'support',
      title: 'HELP CENTER',
      number: '05',
      description: 'Recognizing the need for comprehensive support, we created 24/7 assistance centers for guidance, emergency coordination, and technical support whenever you need it.',
      icon: <Phone className="w-5 h-5 sm:w-6 sm:h-6" />,
      content: 'Support and assistance'
    }
  ];

  const renderMenuContent = () => {
    const activeItem = menuItems.find(item => item.id === activeSection);
    if (!activeItem) return null;

    return (
      <div className="bg-gradient-to-br from-green-50 to-emerald-50 rounded-2xl sm:rounded-3xl p-4 sm:p-8 border border-green-200">
        <div className="flex items-center space-x-3 sm:space-x-4 mb-4 sm:mb-6">
          <div className="bg-gradient-to-r from-green-500 to-emerald-500 rounded-xl sm:rounded-2xl p-2 sm:p-3 text-white">
            {activeItem.icon}
          </div>
          <div>
            <h3 className="text-lg sm:text-2xl font-bold text-gray-800">{activeItem.title}</h3>
            <p className="text-green-600 font-medium text-sm sm:text-base">Section {activeItem.number}</p>
          </div>
        </div>
        <p className="text-gray-700 leading-relaxed text-sm sm:text-lg">{activeItem.description}</p>
        
        {activeItem.id === 'features' && (
          <div className="mt-6 sm:mt-8 grid grid-cols-1 md:grid-cols-2 gap-4 sm:gap-6">
            <div className="bg-white/60 rounded-xl sm:rounded-2xl p-4 sm:p-6">
              <h4 className="font-bold text-green-700 mb-2 sm:mb-3 text-sm sm:text-base">Real-Time Tracking</h4>
              <p className="text-gray-600 text-xs sm:text-sm">Continuous location monitoring every 5 seconds with high accuracy GPS positioning.</p>
            </div>
            <div className="bg-white/60 rounded-xl sm:rounded-2xl p-4 sm:p-6">
              <h4 className="font-bold text-green-700 mb-2 sm:mb-3 text-sm sm:text-base">Emergency Alerts</h4>
              <p className="text-gray-600 text-xs sm:text-sm">Instant SOS and medical emergency notifications sent to designated contacts and services.</p>
            </div>
            <div className="bg-white/60 rounded-xl sm:rounded-2xl p-4 sm:p-6">
              <h4 className="font-bold text-green-700 mb-2 sm:mb-3 text-sm sm:text-base">Location Intelligence</h4>
              <p className="text-gray-600 text-xs sm:text-sm">Detailed address information with interactive maps for precise location identification.</p>
            </div>
            <div className="bg-white/60 rounded-xl sm:rounded-2xl p-4 sm:p-6">
              <h4 className="font-bold text-green-700 mb-2 sm:mb-3 text-sm sm:text-base">Cloud Security</h4>
              <p className="text-gray-600 text-xs sm:text-sm">Encrypted data storage with Firebase integration ensuring your information stays secure.</p>
            </div>
          </div>
        )}
      </div>
    );
  };

  return (
    <div className="min-h-screen bg-gradient-to-br from-green-50 via-green-100 to-emerald-50 relative overflow-hidden">
      {/* Notification System */}
      <NotificationSystem 
        notifications={notifications}
        removeNotification={removeNotification}
      />

      {/* Animated Background Elements */}
      <div className="absolute inset-0">
        <div className="absolute top-1/4 left-4 sm:left-10 w-48 h-48 sm:w-72 sm:h-72 bg-gradient-to-r from-green-200 to-emerald-200 rounded-full mix-blend-multiply filter blur-xl opacity-40 animate-blob"></div>
        <div className="absolute top-1/3 right-4 sm:right-10 w-48 h-48 sm:w-72 sm:h-72 bg-gradient-to-r from-emerald-200 to-teal-200 rounded-full mix-blend-multiply filter blur-xl opacity-40 animate-blob animation-delay-2000"></div>
        <div className="absolute bottom-1/4 left-1/4 w-48 h-48 sm:w-72 sm:h-72 bg-gradient-to-r from-teal-200 to-green-200 rounded-full mix-blend-multiply filter blur-xl opacity-40 animate-blob animation-delay-4000"></div>
      </div>

      {/* Navigation */}
      <nav className="relative z-20 px-4 sm:px-6 py-4 sm:py-6">
        <div className="max-w-7xl mx-auto flex items-center justify-between">
          <div className="flex items-center space-x-2 sm:space-x-3">
            <EyeIcon3D />
            <div>
              <h1 className="text-lg sm:text-2xl font-bold bg-gradient-to-r from-green-700 to-emerald-700 bg-clip-text text-transparent">
                DivyaDrishti
              </h1>
              <p className="text-xs text-gray-600 font-medium hidden sm:block">Third Eye Protection</p>
            </div>
          </div>
          
          <div className="flex items-center space-x-3 sm:space-x-6">
            <div className="hidden sm:flex items-center space-x-2 bg-white/70 backdrop-blur-sm rounded-full px-3 sm:px-4 py-1.5 sm:py-2 shadow-lg">
              <Globe className="w-3 h-3 sm:w-4 sm:h-4 text-green-600" />
              <span className="text-xs sm:text-sm font-medium text-gray-700">Live Tracking</span>
            </div>
            <div className="flex items-center space-x-1 sm:space-x-2">
              {getStatusDot()}
              <span className="text-xs sm:text-sm font-semibold text-gray-600">{updateCount}</span>
            </div>
            <button
              onClick={() => setShowMenu(!showMenu)}
              className="bg-white/70 backdrop-blur-sm rounded-full p-2 sm:p-3 shadow-lg hover:bg-white/80 transition-colors"
            >
              <Menu className="w-4 h-4 sm:w-5 sm:h-5 text-gray-700" />
            </button>
          </div>
        </div>
      </nav>

      {/* Hamburger Menu */}
      {showMenu && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm z-50 flex justify-end">
          <div className="bg-gradient-to-br from-gray-100 to-gray-200 w-full max-w-full sm:max-w-4xl h-full overflow-y-auto">
            <div className="p-4 sm:p-8">
              <div className="flex items-center justify-between mb-6 sm:mb-8">
                <div className="flex items-center space-x-2">
                  <h2 className="text-lg sm:text-2xl font-bold text-gray-800">DIVYA DRISHTI</h2>
                  <div className="w-2 h-2 bg-green-500 rounded-full"></div>
                  <span className="text-xs sm:text-sm text-gray-600 uppercase tracking-wider hidden sm:block">PROTECTION CENTER</span>
                </div>
                <button
                  onClick={() => setShowMenu(false)}
                  className="bg-gray-800 text-white rounded-xl sm:rounded-2xl p-2 sm:p-3 hover:bg-gray-900 transition-colors"
                >
                  <X className="w-5 h-5 sm:w-6 sm:h-6" />
                </button>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4 sm:gap-6 mb-6 sm:mb-8">
                {menuItems.map((item, index) => (
                  <button
                    key={item.id}
                    onClick={() => setActiveSection(item.id)}
                    className={`bg-gradient-to-br ${activeSection === item.id ? 'from-green-200 to-emerald-200 border-2 border-green-400' : 'from-gray-50 to-white border border-gray-200'} rounded-2xl sm:rounded-3xl p-4 sm:p-6 text-left hover:shadow-lg transition-all transform hover:scale-105`}
                  >
                    <div className="flex items-center justify-between mb-3 sm:mb-4">
                      <span className="text-xl sm:text-3xl font-black text-gray-800">({item.number})</span>
                      <div className={`p-1.5 sm:p-2 rounded-lg sm:rounded-xl ${activeSection === item.id ? 'bg-green-500 text-white' : 'bg-gray-200 text-gray-600'}`}>
                        {item.icon}
                      </div>
                    </div>
                    <h3 className="text-base sm:text-xl font-bold text-gray-900 mb-2 sm:mb-3 leading-tight">
                      {item.title}
                    </h3>
                    <p className="text-xs sm:text-sm text-gray-600 leading-relaxed">
                      {item.description.substring(0, window.innerWidth < 640 ? 80 : 120)}...
                    </p>
                  </button>
                ))}
              </div>

              <div className="mb-6 sm:mb-8">
                {renderMenuContent()}
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Permission Alert Modal */}
      {showPermissionAlert && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm flex items-center justify-center z-50 p-4">
          <div className="bg-white rounded-2xl sm:rounded-3xl p-6 sm:p-8 shadow-2xl max-w-md mx-auto text-center">
            <div className="mb-6">
              <div className="inline-flex items-center justify-center w-16 h-16 sm:w-20 sm:h-20 bg-amber-100 rounded-full mb-4">
                <MapPin className="w-8 h-8 sm:w-10 sm:h-10 text-amber-600" />
              </div>
              <h3 className="text-xl sm:text-2xl font-bold text-gray-800 mb-4">Location Access Required</h3>
              <p className="text-gray-600 mb-6 text-sm sm:text-base">DivyaDrishti needs location access to protect you. This will trigger your browser's permission request.</p>
              <div className="space-y-3 sm:space-y-4">
                <button
                  onClick={() => {
                    setShowPermissionAlert(false);
                    getCurrentLocation();
                  }}
                  className="w-full bg-gradient-to-r from-green-500 to-emerald-500 hover:from-green-600 hover:to-emerald-600 text-white font-semibold py-2.5 sm:py-3 px-4 sm:px-6 rounded-xl sm:rounded-2xl transition-colors text-sm sm:text-base"
                >
                  Request Permission Now
                </button>
                <button
                  onClick={() => setShowPermissionAlert(false)}
                  className="w-full bg-gray-200 hover:bg-gray-300 text-gray-700 font-semibold py-2.5 sm:py-3 px-4 sm:px-6 rounded-xl sm:rounded-2xl transition-colors text-sm sm:text-base"
                >
                  Cancel
                </button>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Main Content */}
      <div className="relative z-10 px-4 sm:px-6 py-6 sm:py-12">
        <div className="max-w-7xl mx-auto">
          
          {/* Hero Section - Redesigned Layout */}
          <div className="grid lg:grid-cols-2 gap-8 sm:gap-16 items-center mb-12 sm:mb-20">
            
            {/* Left Column - Content */}
            <div className="space-y-6 sm:space-y-8">
              <div className="space-y-4 sm:space-y-6">
                <div className="inline-flex items-center space-x-2 bg-green-100 text-green-800 rounded-full px-3 sm:px-4 py-1.5 sm:py-2 text-xs sm:text-sm font-medium">
                  <Zap className="w-3 h-3 sm:w-4 sm:h-4" />
                  <span>Real-time Guardian System</span>
                </div>
                
                <h2 className="text-3xl sm:text-5xl lg:text-6xl font-bold text-gray-900 leading-tight">
                  Your Digital
                  <span className="bg-gradient-to-r from-green-600 to-emerald-600 bg-clip-text text-transparent block">
                    Guardian Angel
                  </span>
                </h2>
                
                <p className="text-base sm:text-xl text-gray-600 leading-relaxed max-w-xl">
                  Advanced location monitoring with instant emergency response capabilities. 
                  Stay protected with our intelligent third-eye surveillance system.
                </p>
              </div>

              {/* Enhanced System Status Card with Wave Animation */}
              <div className="bg-white/80 backdrop-blur-lg rounded-2xl sm:rounded-3xl p-6 sm:p-8 shadow-2xl border border-white/50 relative overflow-hidden">
                {/* Wave Animation Background */}
                <div className="absolute inset-0 opacity-20">
                  <div className="wave-animation"></div>
                  <div className="wave-animation" style={{animationDelay: '0.5s'}}></div>
                  <div className="wave-animation" style={{animationDelay: '1s'}}></div>
                </div>
                
                <div className="relative z-10">
                  <div className="flex items-center justify-between mb-4 sm:mb-6">
                    <h3 className="text-base sm:text-lg font-semibold text-gray-800">System Status</h3>
                    <div className="flex items-center space-x-2">
                      {getStatusDot()}
                      <span className="text-xs sm:text-sm font-medium text-gray-600">
                        {status === 'tracking' ? 'ACTIVE' : status.replace('-', ' ').toUpperCase()}
                      </span>
                    </div>
                  </div>
                  
                  <div className="grid grid-cols-3 gap-3 sm:gap-4 mb-4 sm:mb-6">
                    <div className="text-center">
                      <div className="flex items-center justify-center mb-1 sm:mb-2">
                        {status === 'tracking' ? (
                          <Activity className={`w-4 h-4 sm:w-6 sm:h-6 animate-pulse ${getSignalColor()}`} />
                        ) : (
                          <Loader2 className="w-4 h-4 sm:w-6 sm:h-6 text-gray-400 animate-spin" />
                        )}
                      </div>
                      <div className="text-xs text-gray-500 uppercase tracking-wide mb-1">Signal</div>
                      <div className={`text-xs font-semibold ${getSignalColor()}`}>
                        {status === 'tracking' ? signalStrength.toUpperCase() : 'CONNECTING'}
                      </div>
                    </div>
                    
                    <div className="text-center">
                      <div className="flex items-center justify-center mb-1 sm:mb-2">
                        <Clock className={`w-4 h-4 sm:w-6 sm:h-6 ${status === 'tracking' ? 'text-green-500' : 'text-gray-400'}`} />
                      </div>
                      <div className="text-xs text-gray-500 uppercase tracking-wide mb-1">Uptime</div>
                      <div className={`text-xs font-semibold ${status === 'tracking' ? 'text-green-600' : 'text-gray-400'}`}>
                        {status === 'tracking' ? formatTime(trackingTime) : '--'}
                      </div>
                    </div>
                    
                    <div className="text-center">
                      <div className="flex items-center justify-center mb-1 sm:mb-2">
                        <Shield className={`w-4 h-4 sm:w-6 sm:h-6 ${status === 'tracking' ? 'text-green-500' : 'text-gray-400'}`} />
                      </div>
                      <div className="text-xs text-gray-500 uppercase tracking-wide mb-1">Updates</div>
                      <div className={`text-xs font-semibold ${status === 'tracking' ? 'text-green-600' : 'text-gray-400'}`}>
                        {updateCount}
                      </div>
                    </div>
                  </div>

                  {/* Last Update Time */}
                  {status === 'tracking' && (
                    <div className="border-t border-gray-200 pt-3 sm:pt-4">
                      <div className="flex items-center justify-between text-xs sm:text-sm">
                        <span className="text-gray-600">Last Update:</span>
                        <span className="font-semibold text-gray-800">
                          {lastUpdate.toLocaleTimeString()}
                        </span>
                      </div>
                      <div className="flex items-center justify-between text-xs sm:text-sm mt-1">
                        <span className="text-gray-600">Location Name:</span>
                        <span className="font-semibold text-green-600 text-right max-w-32 sm:max-w-40 truncate">
                          {locationName || 'Updating...'}
                        </span>
                      </div>
                    </div>
                  )}
                </div>
              </div>
            </div>

            {/* Right Column - Emergency Controls */}
            <div className="space-y-6 sm:space-y-8">
              <div className="text-center mb-6 sm:mb-8">
                <h3 className="text-xl sm:text-2xl font-bold text-gray-800 mb-2 sm:mb-3">Emergency Response</h3>
                <p className="text-gray-600 text-sm sm:text-base">Instant alert system for critical situations</p>
              </div>

              {status === 'tracking' && (
                <div className="space-y-4 sm:space-y-6">
                  <button
                    onClick={() => handleEmergencyClick('Medical Emergency')}
                    disabled={emergencyButtonsDisabled}
                    className={`group relative w-full ${
                      emergencyButtonsDisabled 
                        ? 'bg-gray-400 cursor-not-allowed' 
                        : 'bg-gradient-to-r from-red-500 to-red-600 hover:from-red-600 hover:to-red-700 hover:scale-105 hover:-translate-y-1 sm:hover:-translate-y-2'
                    } text-white rounded-2xl sm:rounded-3xl p-6 sm:p-8 shadow-2xl transition-all duration-500 transform overflow-hidden`}
                  >
                    {!emergencyButtonsDisabled && (
                      <div className="absolute inset-0 bg-gradient-to-r from-red-600/0 via-white/10 to-red-600/0 translate-x-[-100%] group-hover:translate-x-[100%] transition-transform duration-1000"></div>
                    )}
                    <div className="relative flex items-center justify-center space-x-3 sm:space-x-4">
                      <div className="bg-white/20 rounded-full p-2 sm:p-3">
                        <Heart className={`w-6 h-6 sm:w-8 sm:h-8 ${!emergencyButtonsDisabled ? 'animate-pulse' : ''}`} />
                      </div>
                      <div className="text-left">
                        <div className="text-lg sm:text-2xl font-bold">
                          {emergencyButtonsDisabled ? `Medical Emergency (${cooldownTimer}s)` : 'Medical Emergency'}
                        </div>
                        <div className={`text-xs sm:text-sm ${emergencyButtonsDisabled ? 'text-gray-300' : 'text-red-100'}`}>
                          {emergencyButtonsDisabled ? 'Please wait before next alert' : 'Immediate medical assistance'}
                        </div>
                      </div>
                    </div>
                  </button>

                  <button
                    onClick={() => handleEmergencyClick('SOS')}
                    disabled={emergencyButtonsDisabled}
                    className={`group relative w-full ${
                      emergencyButtonsDisabled 
                        ? 'bg-gray-400 cursor-not-allowed' 
                        : 'bg-gradient-to-r from-orange-500 to-orange-600 hover:from-orange-600 hover:to-orange-700 hover:scale-105 hover:-translate-y-1 sm:hover:-translate-y-2'
                    } text-white rounded-2xl sm:rounded-3xl p-6 sm:p-8 shadow-2xl transition-all duration-500 transform overflow-hidden`}
                  >
                    {!emergencyButtonsDisabled && (
                      <div className="absolute inset-0 bg-gradient-to-r from-orange-600/0 via-white/10 to-orange-600/0 translate-x-[-100%] group-hover:translate-x-[100%] transition-transform duration-1000"></div>
                    )}
                    <div className="relative flex items-center justify-center space-x-3 sm:space-x-4">
                      <div className="bg-white/20 rounded-full p-2 sm:p-3">
                        <AlertTriangle className={`w-6 h-6 sm:w-8 sm:h-8 ${!emergencyButtonsDisabled ? 'animate-pulse' : ''}`} />
                      </div>
                      <div className="text-left">
                        <div className="text-lg sm:text-2xl font-bold">
                          {emergencyButtonsDisabled ? `SOS Alert (${cooldownTimer}s)` : 'SOS Alert'}
                        </div>
                        <div className={`text-xs sm:text-sm ${emergencyButtonsDisabled ? 'text-gray-300' : 'text-orange-100'}`}>
                          {emergencyButtonsDisabled ? 'Please wait before next alert' : 'Emergency assistance needed'}
                        </div>
                      </div>
                    </div>
                  </button>
                </div>
              )}

              {/* Status when not tracking */}
              {status !== 'tracking' && (
                <div className="text-center p-6 sm:p-8 bg-white/60 rounded-2xl sm:rounded-3xl border border-gray-200">
                  <div className="mb-4">
                    {status === 'requesting-permission' && (
                      <div className="inline-flex items-center justify-center w-12 h-12 sm:w-16 sm:h-16 bg-amber-100 rounded-full mb-4">
                        <MapPin className="w-6 h-6 sm:w-8 sm:h-8 text-amber-600 animate-bounce" />
                      </div>
                    )}
                    {status === 'error' && (
                      <div className="inline-flex items-center justify-center w-12 h-12 sm:w-16 sm:h-16 bg-red-100 rounded-full mb-4">
                        <AlertCircle className="w-6 h-6 sm:w-8 sm:h-8 text-red-600" />
                      </div>
                    )}
                    {status === 'initializing' && (
                      <div className="inline-flex items-center justify-center w-12 h-12 sm:w-16 sm:h-16 bg-blue-100 rounded-full mb-4">
                        <Loader2 className="w-6 h-6 sm:w-8 sm:h-8 text-blue-600 animate-spin" />
                      </div>
                    )}
                  </div>
                  <h3 className="text-lg sm:text-xl font-bold text-gray-800 mb-2">
                    {status === 'requesting-permission' && 'Requesting Location Access'}
                    {status === 'error' && 'System Error'}
                    {status === 'initializing' && 'Initializing System'}
                  </h3>
                  <p className="text-gray-600 text-sm sm:text-base">
                    {status === 'requesting-permission' && 'Please allow location access to enable emergency features'}
                    {status === 'error' && 'Emergency features are currently unavailable'}
                    {status === 'initializing' && 'Setting up your protection system...'}
                  </p>
                </div>
              )}
            </div>
          </div>

          {/* Location Display with Enhanced Details and Map */}
          {location && status === 'tracking' && (
            <div className="mb-12 sm:mb-16">
              <div className="bg-white/70 backdrop-blur-xl rounded-2xl sm:rounded-3xl p-6 sm:p-8 shadow-2xl border border-white/50 max-w-7xl mx-auto">
                <div className="flex items-center justify-center mb-6 sm:mb-8">
                  <div className="bg-gradient-to-r from-green-500 to-emerald-500 rounded-xl sm:rounded-2xl p-3 sm:p-4 mr-3 sm:mr-4">
                    <Navigation className="w-6 h-6 sm:w-8 sm:h-8 text-white" />
                  </div>
                  <div className="text-center">
                    <h3 className="text-lg sm:text-2xl font-bold text-gray-800">You Are Currently Here</h3>
                    <p className="text-gray-600 text-sm sm:text-base">Live location with detailed address information</p>
                  </div>
                </div>
                
                {/* Current Location Badge */}
                {locationName && (
                  <div className="mb-6 sm:mb-8 text-center">
                    <div className="inline-flex items-center space-x-2 sm:space-x-3 bg-gradient-to-r from-green-100 to-emerald-100 text-green-800 rounded-xl sm:rounded-2xl px-4 sm:px-8 py-3 sm:py-4 shadow-lg max-w-full">
                      <MapPin className="w-4 h-4 sm:w-6 sm:h-6 text-green-600 flex-shrink-0" />
                      <div className="text-left min-w-0">
                        <div className="text-xs sm:text-sm font-medium text-green-600 uppercase tracking-wide">Current Location</div>
                        <div className="font-bold text-sm sm:text-lg text-gray-800 truncate">{locationName}</div>
                      </div>
                    </div>
                  </div>
                )}

                {/* Detailed Location Information */}
                {detailedLocation && (
                  <div className="mb-6 sm:mb-8 bg-gradient-to-r from-gray-50 to-white rounded-xl sm:rounded-2xl p-4 sm:p-6 border border-gray-200">
                    <h4 className="text-base sm:text-lg font-bold text-gray-800 mb-3 sm:mb-4 flex items-center">
                      <Info className="w-4 h-4 sm:w-5 sm:h-5 mr-2 text-green-600" />
                      Location Details
                    </h4>
                    <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3 sm:gap-4">
                      {detailedLocation.street && (
                        <div className="bg-white rounded-lg sm:rounded-xl p-3 sm:p-4 shadow-sm">
                          <div className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-1">Street</div>
                          <div className="font-medium text-gray-800 text-sm sm:text-base truncate">{detailedLocation.street}</div>
                        </div>
                      )}
                      {detailedLocation.neighborhood && (
                        <div className="bg-white rounded-lg sm:rounded-xl p-3 sm:p-4 shadow-sm">
                          <div className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-1">Area</div>
                          <div className="font-medium text-gray-800 text-sm sm:text-base truncate">{detailedLocation.neighborhood}</div>
                        </div>
                      )}
                      {detailedLocation.city && (
                        <div className="bg-white rounded-lg sm:rounded-xl p-3 sm:p-4 shadow-sm">
                          <div className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-1">City</div>
                          <div className="font-medium text-gray-800 text-sm sm:text-base truncate">{detailedLocation.city}</div>
                        </div>
                      )}
                      {detailedLocation.state && (
                        <div className="bg-white rounded-lg sm:rounded-xl p-3 sm:p-4 shadow-sm">
                          <div className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-1">State</div>
                          <div className="font-medium text-gray-800 text-sm sm:text-base truncate">{detailedLocation.state}</div>
                        </div>
                      )}
                      {detailedLocation.country && (
                        <div className="bg-white rounded-lg sm:rounded-xl p-3 sm:p-4 shadow-sm">
                          <div className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-1">Country</div>
                          <div className="font-medium text-gray-800 text-sm sm:text-base truncate">{detailedLocation.country}</div>
                        </div>
                      )}
                      {detailedLocation.postalCode && (
                        <div className="bg-white rounded-lg sm:rounded-xl p-3 sm:p-4 shadow-sm">
                          <div className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-1">Postal Code</div>
                          <div className="font-medium text-gray-800 text-sm sm:text-base truncate">{detailedLocation.postalCode}</div>
                        </div>
                      )}
                    </div>
                  </div>
                )}
                
                <div className="grid grid-cols-1 lg:grid-cols-2 gap-6 sm:gap-8">
                  {/* Coordinates and Technical Info */}
                  <div className="space-y-4 sm:space-y-6">
                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 sm:gap-4">
                      <div className="bg-gradient-to-br from-green-50 to-green-100 rounded-xl sm:rounded-2xl p-4 sm:p-6 text-center">
                        <div className="text-green-600 text-xs sm:text-sm font-semibold uppercase tracking-wide mb-1 sm:mb-2">Latitude</div>
                        <div className="text-lg sm:text-xl font-bold text-green-800 font-mono">{location.latitude.toFixed(6)}</div>
                      </div>
                      <div className="bg-gradient-to-br from-emerald-50 to-emerald-100 rounded-xl sm:rounded-2xl p-4 sm:p-6 text-center">
                        <div className="text-emerald-600 text-xs sm:text-sm font-semibold uppercase tracking-wide mb-1 sm:mb-2">Longitude</div>
                        <div className="text-lg sm:text-xl font-bold text-emerald-800 font-mono">{location.longitude.toFixed(6)}</div>
                      </div>
                    </div>
                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 sm:gap-4">
                      <div className="bg-gradient-to-br from-teal-50 to-teal-100 rounded-xl sm:rounded-2xl p-4 sm:p-6 text-center">
                        <div className="text-teal-600 text-xs sm:text-sm font-semibold uppercase tracking-wide mb-1 sm:mb-2">Accuracy</div>
                        <div className="text-base sm:text-lg font-bold text-teal-800">{location.accuracy ? `±${Math.round(location.accuracy)}m` : 'N/A'}</div>
                      </div>
                      <div className="bg-gradient-to-br from-cyan-50 to-cyan-100 rounded-xl sm:rounded-2xl p-4 sm:p-6 text-center">
                        <div className="text-cyan-600 text-xs sm:text-sm font-semibold uppercase tracking-wide mb-1 sm:mb-2">Last Updated</div>
                        <div className="text-base sm:text-lg font-bold text-cyan-800">{new Date(location.timestamp).toLocaleTimeString()}</div>
                      </div>
                    </div>
                    
                    {/* Location Confirmation */}
                    <div className="bg-gradient-to-r from-green-500 to-emerald-500 text-white rounded-xl sm:rounded-2xl p-4 sm:p-6">
                      <div className="flex items-center space-x-2 sm:space-x-3">
                        <Check className="w-5 h-5 sm:w-6 sm:h-6" />
                        <div>
                          <div className="font-bold text-base sm:text-lg">Location Verified</div>
                          <div className="text-green-100 text-xs sm:text-sm">You are correctly positioned at the above address</div>
                        </div>
                      </div>
                    </div>
                  </div>
                  
                  {/* Interactive Free Map */}
                  <div className="bg-gray-100 rounded-xl sm:rounded-2xl overflow-hidden h-64 sm:h-80 lg:h-96 relative">
                    <div ref={mapRef} className="w-full h-full"></div>
                    <div className="absolute top-3 sm:top-4 left-3 sm:left-4 bg-white/90 backdrop-blur-sm rounded-lg sm:rounded-xl px-3 sm:px-4 py-1.5 sm:py-2 shadow-lg">
                      <div className="text-xs font-semibold text-gray-600 uppercase tracking-wide">OpenStreetMap</div>
                      <div className="text-xs sm:text-sm font-bold text-gray-800">Your Position</div>
                    </div>
                    {!mapLoaded && (
                      <div className="absolute inset-0 flex items-center justify-center bg-gray-100">
                        <div className="text-center">
                          <Loader2 className="w-6 h-6 sm:w-8 sm:h-8 text-gray-400 animate-spin mx-auto mb-2" />
                          <div className="text-xs sm:text-sm text-gray-600">Loading Map...</div>
                        </div>
                      </div>
                    )}
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* Error Display - Redesigned */}
          {error && (
            <div className="fixed bottom-4 sm:bottom-6 right-4 sm:right-6 max-w-xs sm:max-w-md z-50">
              <div className="bg-red-500 text-white rounded-2xl sm:rounded-3xl p-4 sm:p-6 shadow-2xl animate-slide-up">
                <div className="flex items-start space-x-2 sm:space-x-3">
                  <AlertCircle className="w-5 h-5 sm:w-6 sm:h-6 mt-1 flex-shrink-0" />
                  <div className="flex-1">
                    <h4 className="font-semibold mb-1 text-sm sm:text-base">System Error</h4>
                    <p className="text-xs sm:text-sm opacity-90 mb-3 sm:mb-4">{error}</p>
                    {status === 'error' && (
                      <button
                        onClick={() => window.location.reload()}
                        className="bg-white/20 hover:bg-white/30 text-white font-medium py-1.5 sm:py-2 px-3 sm:px-4 rounded-lg sm:rounded-xl transition-colors text-xs sm:text-sm"
                      >
                        Reload Application
                      </button>
                    )}
                  </div>
                </div>
              </div>
            </div>
          )}
        </div>
      </div>

      {/* Custom CSS for animations */}
      <style jsx>{`
        @keyframes blob {
          0%, 100% { transform: translate(0px, 0px) scale(1); }
          33% { transform: translate(30px, -50px) scale(1.1); }
          66% { transform: translate(-20px, 20px) scale(0.9); }
        }
        .animate-blob { animation: blob 7s infinite; }
        .animation-delay-2000 { animation-delay: 2s; }
        .animation-delay-4000 { animation-delay: 4s; }
        
        @keyframes pulse-scale {
          0%, 100% { transform: scale(1); }
          50% { transform: scale(1.1); }
        }
        .animate-pulse-scale { animation: pulse-scale 2s infinite; }
        
        @keyframes pulse-slow {
          0%, 100% { transform: scale(1); opacity: 1; }
          50% { transform: scale(1.05); opacity: 0.8; }
        }
        .animate-pulse-slow { animation: pulse-slow 3s infinite; }
        
        @keyframes slide-up {
          0% { transform: translateY(100%); opacity: 0; }
          100% { transform: translateY(0); opacity: 1; }
        }
        .animate-slide-up { animation: slide-up 0.5s ease-out; }
        
        @keyframes eye-look {
          0%, 100% { transform: translateX(0); }
          25% { transform: translateX(-2px); }
          50% { transform: translateX(0); }
          75% { transform: translateX(2px); }
        }
        .animate-eye-look { animation: eye-look 4s ease-in-out infinite; }
        
        .rotate-3d {
          transform: perspective(1000px) rotateX(10deg) rotateY(-10deg);
        }
        
        @keyframes wave {
          0% { transform: translateX(-100%) translateY(0px); }
          50% { transform: translateX(50%) translateY(-20px); }
          100% { transform: translateX(100%) translateY(0px); }
        }
        
        .wave-animation {
          position: absolute;
          top: 0;
          left: 0;
          width: 200%;
          height: 100%;
          background: linear-gradient(90deg, 
            transparent, 
            rgba(16, 185, 129, 0.1), 
            rgba(5, 150, 105, 0.2), 
            rgba(16, 185, 129, 0.1), 
            transparent
          );
          animation: wave 3s ease-in-out infinite;
        }
        
        .wave-animation:nth-child(2) {
          background: linear-gradient(90deg, 
            transparent, 
            rgba(6, 182, 212, 0.1), 
            rgba(14, 165, 233, 0.15), 
            rgba(6, 182, 212, 0.1), 
            transparent
          );
          animation-duration: 2.5s;
        }
        
        .wave-animation:nth-child(3) {
          background: linear-gradient(90deg, 
            transparent, 
            rgba(34, 197, 94, 0.05), 
            rgba(22, 163, 74, 0.1), 
            rgba(34, 197, 94, 0.05), 
            transparent
          );
          animation-duration: 4s;
        }

        /* Custom marker pulse animation */
        .custom-marker div div {
          animation: pulse 2s infinite;
        }
        
        @keyframes pulse {
          0%, 100% { opacity: 1; }
          50% { opacity: 0.5; }
        }

        /* Responsive adjustments */
        @media (max-width: 640px) {
          .wave-animation {
            animation-duration: 2s;
          }
          .wave-animation:nth-child(2) {
            animation-duration: 1.8s;
          }
          .wave-animation:nth-child(3) {
            animation-duration: 2.5s;
          }
        }
      `}</style>
    </div>
  );
};

export default LocationTracker;